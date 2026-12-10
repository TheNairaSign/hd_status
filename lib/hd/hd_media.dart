import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../api/api_models.dart';
import '../engine/constants.dart';
import '../channels/media_probe_channel.dart';
import '../channels/video_encoder_channel.dart';
import '../models/media_info.dart';
import '../services/share_paths.dart';

/// One thing to post in HD: a whole photo/video, or one time range of a
/// long video (a Status clip).
class HdPostSource {
  const HdPostSource({
    required this.info,
    this.start,
    this.end,
    this.clipNumber,
    this.caption,
  });

  final MediaInfo info;
  final Duration? start;
  final Duration? end;

  /// 1-based clip index when this is one segment of a split video.
  final int? clipNumber;
  final String? caption;

  bool get isVideo => info.type == MediaType.video;
  String get kind => isVideo ? 'video' : 'image';

  Duration get duration {
    if (start != null && end != null) return end! - start!;
    return info.duration ?? Duration.zero;
  }

  HdPostSource withCaption(String? caption) =>
      HdPostSource(info: info, start: start, end: end, clipNumber: clipNumber, caption: caption);
}

/// A file ready for POST /v1/media/upload-url.
class PreparedMedia {
  const PreparedMedia({required this.path, required this.contentType, required this.sizeBytes});

  final String path;
  final String contentType;
  final int sizeBytes;
}

enum PrepareStage { reading, encoding, checking }

class HdPrepareException implements Exception {
  const HdPrepareException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What an encoded HD video should aim for: the server's `targetBytes`
/// (~31 MB) when it does the final encode itself, otherwise the original
/// spec §4.2 target of 15.5 MB (never above 97% of the server's limit).
int hdTargetBytes(MediaLimit videoLimit) =>
    videoLimit.targetBytes ?? math.min(15500000, (videoLimit.maxBytes * 0.97).floor());

/// Whether a source can be uploaded exactly as it is, with no encode at all
/// (brief, "HD video: what changes in the app" §1). Only when the server
/// makes the final file: it checks codec, frame rate, rotation and timing
/// itself, so the app deliberately doesn't.
bool canUploadUnchanged(HdPostSource source, MediaLimit videoLimit) {
  final info = source.info;
  if (!videoLimit.serverEncodes) return false;
  if (source.start != null || source.end != null) return false; // a clip, not the whole video
  if (source.duration > const Duration(seconds: kSegmentSeconds)) return false;
  if (info.sizeBytes <= 0 || info.sizeBytes > videoLimit.targetBytes!) return false;
  return videoLimit.contentTypes.contains(info.mimeType);
}

/// Bitrate + resolution for one HD video, from the budget:
/// video kbps ≈ targetBytes × 8 / duration × 0.98 − 128.
class HdVideoPlan {
  const HdVideoPlan({required this.width, required this.height, required this.videoKbps});

  final int width;
  final int height;
  final int videoKbps;

  static const audioKbps = 128;

  /// Ceiling for very short clips, where the size budget alone would ask
  /// for more than any phone encoder usefully produces.
  static const _maxKbps = 20000;

  static const _minKbps = 300;

  /// [sourceBitrateBps] caps the result: never encode a video at a higher
  /// bitrate than it came in with, which only makes the upload bigger. The
  /// server picks the final resolution, so this just fits the 1080p box
  /// (no lower step for long clips any more).
  factory HdVideoPlan.forSource({
    required int displayWidth,
    required int displayHeight,
    required Duration duration,
    required int targetBytes,
    int? sourceBitrateBps,
  }) {
    final seconds = math.max(1.0, duration.inMilliseconds / 1000);
    // 2% for MP4 container overhead.
    final totalKbps = (targetBytes * 8 / 1000 / seconds) * 0.98;
    var ceiling = _maxKbps;
    if (sourceBitrateBps != null && sourceBitrateBps > 0) {
      ceiling = math.min(ceiling, math.max(_minKbps, sourceBitrateBps ~/ 1000));
    }
    final videoKbps = (totalKbps - audioKbps).floor().clamp(_minKbps, ceiling);

    final portrait = displayHeight >= displayWidth;
    final boxW = portrait ? 1080 : 1920;
    final boxH = portrait ? 1920 : 1080;

    // Contain-fit, never upscale: upscaling would only spend bits on
    // invented pixels.
    var w = displayWidth > 0 ? displayWidth : boxW;
    var h = displayHeight > 0 ? displayHeight : boxH;
    final scale = math.min(1.0, math.min(boxW / w, boxH / h));
    w = _even((w * scale).round());
    h = _even((h * scale).round());
    return HdVideoPlan(width: w, height: h, videoKbps: videoKbps);
  }

  /// The resolution tiers to fall back through, by short side.
  static const _tiers = [1080, 720, 540];

  /// The next plan after an encode came out at [sizeBytes], over
  /// [targetBytes]: bitrate scaled down to fit (with margin), and when
  /// [dropResolution], the next tier down too. Resolution is what moves
  /// the device's own bitrate floor, which ignores lower bitrate requests.
  HdVideoPlan afterOversize({required int sizeBytes, required int targetBytes, required bool dropResolution}) {
    final ratio = targetBytes / sizeBytes * 0.92;
    final kbps = math.max(300, (videoKbps * ratio).floor());
    if (!dropResolution) return HdVideoPlan(width: width, height: height, videoKbps: kbps);

    final short = math.min(width, height);
    final nextShort = _tiers.firstWhere((t) => t < short, orElse: () => short);
    if (nextShort == short) return HdVideoPlan(width: width, height: height, videoKbps: kbps);
    final scale = nextShort / short;
    return HdVideoPlan(
      width: _even((width * scale).round()),
      height: _even((height * scale).round()),
      videoKbps: kbps,
    );
  }

  /// Rough output size for the Long video screen's per-clip estimate.
  static int estimateBytes(Duration clip, int targetBytes, {int? sourceBytesPerSecond}) {
    final seconds = clip.inMilliseconds / 1000;
    final budget = targetBytes.toDouble();
    if (sourceBytesPerSecond == null) return budget.round();
    return math.min(budget, sourceBytesPerSecond * seconds).round();
  }

  static int _even(int v) => v.isOdd ? v - 1 : v;
}

/// Encodes a [HdPostSource] to meet the Cloud API limits: H.264/AAC
/// faststart MP4 ≤ target for video, JPEG ≤ limit for photos.
class HdMediaPreparer {
  HdMediaPreparer({required this.config});

  final RemoteConfig config;

  static const _cloudChannel = MethodChannel('com.example.hd_status/cloud_media');
  final _encoder = VideoEncoderChannel();
  StreamSubscription<EncodeEvent>? _sub;
  Completer<bool>? _done;
  bool _cancelled = false;
  int _pass = 0;

  /// True while re-encoding a video that came out over the size limit.
  bool get shrinking => _pass > 0;

  /// Share of the progress bar each encode pass ends at. A retry continues
  /// from where the previous pass stopped instead of starting again at 0%.
  static const _passEnds = [0.6, 0.85, 0.95, 0.99];

  /// Native cancel emits no event, so the pending encode is completed here
  /// or `prepare` would wait forever.
  Future<void> cancel() async {
    _cancelled = true;
    await _encoder.cancelEncode();
    final done = _done;
    if (done != null && !done.isCompleted) done.complete(false);
  }

  Future<PreparedMedia> prepare(
    HdPostSource source, {
    void Function(PrepareStage stage, double progress)? onProgress,
  }) async {
    _cancelled = false;
    _pass = 0;
    onProgress?.call(PrepareStage.reading, 0);
    if (!File(source.info.filePath).existsSync()) {
      throw const HdPrepareException("This file isn't on your phone any more.");
    }
    return source.isVideo ? _prepareVideo(source, onProgress) : _prepareImage(source, onProgress);
  }

  Future<PreparedMedia> _prepareImage(
    HdPostSource source,
    void Function(PrepareStage, double)? onProgress,
  ) async {
    onProgress?.call(PrepareStage.encoding, 0);
    final out = await SharePaths.newOutputPath('jpg', prefix: 'hd_photo');
    final Map<Object?, Object?>? result;
    try {
      result = await _cloudChannel.invokeMapMethod<Object?, Object?>('prepareImage', {
        'inputPath': source.info.filePath,
        'outputPath': out,
        'maxBytes': config.imageLimit.maxBytes,
      });
    } on PlatformException catch (e) {
      throw HdPrepareException(e.message ?? "We couldn't prepare this photo.");
    }
    onProgress?.call(PrepareStage.checking, 1);
    final size = (result?['sizeBytes'] as num?)?.toInt() ?? File(out).lengthSync();
    if (size > config.imageLimit.maxBytes) {
      throw const HdPrepareException("This photo is too large to send in HD.");
    }
    return PreparedMedia(path: out, contentType: 'image/jpeg', sizeBytes: size);
  }

  Future<PreparedMedia> _prepareVideo(
    HdPostSource source,
    void Function(PrepareStage, double)? onProgress,
  ) async {
    final info = source.info;
    final swap = info.rotationDegrees % 180 != 0;
    final displayW = (swap ? info.height : info.width) ?? 0;
    final displayH = (swap ? info.width : info.height) ?? 0;
    final target = hdTargetBytes(config.videoLimit);

    if (canUploadUnchanged(source, config.videoLimit)) {
      onProgress?.call(PrepareStage.checking, 1);
      return PreparedMedia(path: info.filePath, contentType: info.mimeType!, sizeBytes: info.sizeBytes);
    }

    var plan = HdVideoPlan.forSource(
      displayWidth: displayW,
      displayHeight: displayH,
      duration: source.duration,
      targetBytes: target,
      sourceBitrateBps: info.bitrateBps,
    );

    // Over the target → lower the bitrate once; still over → the device is
    // likely overriding it (Android 13+'s VBR quality floor scales with
    // pixel count), so drop a resolution tier on each later attempt. This
    // is only a fallback for such devices; the planned resolution is always
    // the 1080p box.
    for (var attempt = 0; attempt < _passEnds.length; attempt++) {
      if (_cancelled) throw const HdPrepareException('Cancelled');
      _pass = attempt;
      final from = attempt == 0 ? 0.0 : _passEnds[attempt - 1];
      final to = _passEnds[attempt];
      final out = await SharePaths.newOutputPath('mp4', prefix: 'hd_video');
      final ok = await _encode(
        source,
        out,
        plan,
        (stage, p) => onProgress?.call(stage, stage == PrepareStage.encoding ? from + (to - from) * p : p),
      );
      if (_cancelled) throw const HdPrepareException('Cancelled');
      if (!ok || !File(out).existsSync()) {
        throw const HdPrepareException("We couldn't prepare this video. Try a different one.");
      }

      final size = File(out).lengthSync();
      if (size <= target) {
        onProgress?.call(PrepareStage.checking, 1);
        return PreparedMedia(path: out, contentType: 'video/mp4', sizeBytes: size);
      }
      File(out).deleteSync();
      plan = plan.afterOversize(sizeBytes: size, targetBytes: target, dropResolution: attempt >= 1);
    }
    throw HdPrepareException(
      "We couldn't get this video under ${(target / 1000000).round()} MB on this phone. Try a shorter clip.",
    );
  }

  Future<bool> _encode(
    HdPostSource source,
    String out,
    HdVideoPlan plan,
    void Function(PrepareStage, double)? onProgress,
  ) async {
    final done = _done = Completer<bool>();
    _sub = _encoder.events.listen((event) {
      switch (event) {
        case EncodeProgress(:final progress):
          onProgress?.call(PrepareStage.encoding, progress);
        case EncodeCompleted():
          if (!done.isCompleted) done.complete(true);
        case EncodeError():
          if (!done.isCompleted) done.complete(false);
      }
    });
    onProgress?.call(PrepareStage.encoding, 0);
    try {
      await _encoder.startEncode(
        inputPath: source.info.filePath,
        outputPath: out,
        targetWidth: plan.width,
        targetHeight: plan.height,
        targetVideoKbps: plan.videoKbps,
        startMs: source.start?.inMilliseconds ?? -1,
        endMs: source.end?.inMilliseconds ?? -1,
        cloudCompatible: true,
      );
      return await done.future;
    } finally {
      await _sub?.cancel();
      _sub = null;
      _done = null;
    }
  }
}

/// Probes a file into [MediaInfo] for the HD path.
Future<MediaInfo> probeForHd(String path, String name) => MediaProbeChannel().probe(path, name);
