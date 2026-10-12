import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../api/api_models.dart';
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

/// Spec §4.2 target size: aim for 15.5 MB (decimal, as the spec's bitrate
/// formula uses), never above the server's own limit.
int hdTargetBytes(MediaLimit videoLimit) => math.min(15500000, (videoLimit.maxBytes * 0.97).floor());

/// Bitrate + resolution for one HD video, from the spec's budget:
/// video kbps ≈ (15.5 × 8000 / duration_s) − 128.
class HdVideoPlan {
  const HdVideoPlan({required this.width, required this.height, required this.videoKbps});

  final int width;
  final int height;
  final int videoKbps;

  static const audioKbps = 128;

  /// Below this budget 1080p starts to look worse than 720p at the same
  /// bitrate; the spec's table switches at roughly the 60 s mark (~1.9 Mbps).
  static const _fullHdFloorKbps = 2500;

  /// Very short clips would otherwise get absurd bitrates the hardware
  /// encoder clamps anyway.
  static const _maxKbps = 12000;

  factory HdVideoPlan.forSource({
    required int displayWidth,
    required int displayHeight,
    required Duration duration,
    required int targetBytes,
  }) {
    final seconds = math.max(1.0, duration.inMilliseconds / 1000);
    // 2% for MP4 container overhead.
    final totalKbps = (targetBytes * 8 / 1000 / seconds) * 0.98;
    final videoKbps = (totalKbps - audioKbps).floor().clamp(300, _maxKbps);

    final portrait = displayHeight >= displayWidth;
    final short = videoKbps >= _fullHdFloorKbps ? 1080 : 720;
    final long = videoKbps >= _fullHdFloorKbps ? 1920 : 1280;
    final boxW = portrait ? short : long;
    final boxH = portrait ? long : short;

    // Contain-fit, never upscale: there's no recompression after the Cloud
    // API, so upscaling would only spend bits on invented pixels.
    var w = displayWidth > 0 ? displayWidth : boxW;
    var h = displayHeight > 0 ? displayHeight : boxH;
    final scale = math.min(1.0, math.min(boxW / w, boxH / h));
    w = _even((w * scale).round());
    h = _even((h * scale).round());
    return HdVideoPlan(width: w, height: h, videoKbps: videoKbps);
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

    var plan = HdVideoPlan.forSource(
      displayWidth: displayW,
      displayHeight: displayH,
      duration: source.duration,
      targetBytes: target,
    );

    // Hardware VBR can overshoot its average; re-encode at a proportionally
    // lower bitrate if the file lands over the limit.
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_cancelled) throw const HdPrepareException('Cancelled');
      final out = await SharePaths.newOutputPath('mp4', prefix: 'hd_video');
      final ok = await _encode(source, out, plan, onProgress);
      if (_cancelled) throw const HdPrepareException('Cancelled');
      if (!ok || !File(out).existsSync()) {
        throw const HdPrepareException("We couldn't prepare this video. Try a different one.");
      }

      onProgress?.call(PrepareStage.checking, 1);
      final size = File(out).lengthSync();
      if (size <= target) {
        return PreparedMedia(path: out, contentType: 'video/mp4', sizeBytes: size);
      }
      File(out).deleteSync();
      final ratio = target / size * 0.92;
      plan = HdVideoPlan(
        width: plan.width,
        height: plan.height,
        videoKbps: math.max(300, (plan.videoKbps * ratio).floor()),
      );
    }
    throw const HdPrepareException("This video is too long to fit in one HD post.");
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
