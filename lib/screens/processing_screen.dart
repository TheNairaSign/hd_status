import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../channels/video_encoder_channel.dart';
import '../models/encoding_plan.dart';
import '../models/media_info.dart';
import '../models/share_output.dart';
import '../processors/image_processor.dart';
import '../services/quota_ledger.dart';
import '../services/share_paths.dart';
import '../services/storage_check_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';
import 'result_screen.dart';

/// S05 Processing ("Share without HD"). Only reached for a real re-encode,
/// which never changes resolution (see OptimizationEngine). Uses the same
/// 2.0 Preparing layout as the HD flow.
class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({super.key, required this.mediaInfo, required this.plan});

  final MediaInfo mediaInfo;
  final EncodingPlan plan;

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  static const _reading = 0;
  static const _encoding = 1;
  static const _checking = 2;

  final _ledger = QuotaLedger();
  final _videoEncoder = VideoEncoderChannel();
  StreamSubscription<EncodeEvent>? _sub;
  Timer? _imageProgressTicker;

  double _progress = 0;
  int _stageIndex = _reading;
  bool _reserved = false;
  bool _failed = false;
  bool _cancelled = false;
  String? _errorMessage;

  bool get _isVideo => widget.mediaInfo.type == MediaType.video;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _imageProgressTicker?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_isVideo) {
      await _runVideo();
    } else {
      await _runImage();
    }
  }

  Future<void> _runImage() async {
    setState(() {
      _stageIndex = _encoding;
      _progress = 0.05;
    });

    // ImageProcessor.optimize() has no real progress stream (it's a single
    // background-isolate call) — ease the displayed value toward 90% so the
    // UI visibly moves, then complete on success.
    _imageProgressTicker = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!mounted) return;
      setState(() => _progress += (0.9 - _progress) * 0.15);
    });

    try {
      final outputPath = await ImageProcessor().optimize(widget.mediaInfo.filePath);
      _imageProgressTicker?.cancel();
      if (_cancelled) return;
      _goToResult(outputPath, File(outputPath).lengthSync());
    } catch (e) {
      _imageProgressTicker?.cancel();
      if (_cancelled) return;
      _fail("We couldn't prepare this photo.");
    }
  }

  Future<void> _runVideo() async {
    final hasSpace = await StorageCheckService().hasEnoughSpaceFor(widget.mediaInfo.sizeBytes);
    if (!hasSpace) {
      _fail("There isn't enough space to finish. Free up some storage and try again.");
      return;
    }

    final reserved = await _ledger.reserve(QuotaKind.video);
    if (!reserved) {
      _fail("You've used today's videos. Go back and choose an image, or go Pro.");
      return;
    }
    _reserved = true;

    final outputPath = await SharePaths.newOutputPath('mp4');

    _sub = _videoEncoder.events.listen((event) {
      switch (event) {
        case EncodeProgress(:final progress):
          setState(() {
            _stageIndex = _encoding;
            _progress = 0.05 + progress * 0.85;
          });
        case EncodeCompleted(:final outputPath):
          _onVideoCompleted(outputPath);
        case EncodeError(:final message):
          _onVideoFailed(message);
      }
    });

    await _videoEncoder.startEncode(
      inputPath: widget.mediaInfo.filePath,
      outputPath: outputPath,
      targetWidth: widget.plan.targetWidth,
      targetHeight: widget.plan.targetHeight,
      targetVideoKbps: widget.plan.targetVideoKbps,
    );
  }

  Future<void> _onVideoCompleted(String outputPath) async {
    await _sub?.cancel();
    await _ledger.commit(QuotaKind.video);
    _reserved = false;
    final size = File(outputPath).existsSync() ? File(outputPath).lengthSync() : 0;
    _goToResult(outputPath, size);
  }

  Future<void> _onVideoFailed(String message) async {
    await _sub?.cancel();
    if (_reserved) {
      await _ledger.release(QuotaKind.video);
      _reserved = false;
    }
    _fail("We couldn't prepare this video.");
  }

  void _goToResult(String outputPath, int sizeBytes) {
    if (!mounted) return;
    setState(() {
      _stageIndex = _checking;
      _progress = 1.0;
    });
    if (sizeBytes <= 0) {
      _fail(_isVideo ? "We couldn't prepare this video." : "We couldn't prepare this photo.");
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          output: ShareOutput(
            filePath: outputPath,
            fileName: outputPath.split('/').last,
            mimeType: _isVideo ? 'video/mp4' : 'image/jpeg',
            sizeBytes: sizeBytes,
            isVideo: _isVideo,
          ),
        ),
      ),
    );
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _failed = true;
      _errorMessage = message;
    });
  }

  Future<bool> _confirmCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isVideo ? 'Stop preparing this video?' : 'Stop preparing this photo?'),
        content: Text(_isVideo
            ? "Your video allowance won't be used."
            : 'You can choose it again any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep going')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Stop')),
        ],
      ),
    );
    if (confirmed != true) return false;

    _cancelled = true;
    _imageProgressTicker?.cancel();
    await _sub?.cancel();
    await _videoEncoder.cancelEncode();
    if (_reserved) {
      await _ledger.release(QuotaKind.video);
      _reserved = false;
    }
    return true;
  }

  Future<void> _cancel() async {
    final navigator = Navigator.of(context);
    if (await _confirmCancel()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _failed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
            child: _failed ? _buildError(context) : _buildProgress(context),
          ),
        ),
      ),
    );
  }

  Widget _buildProgress(BuildContext context) {
    final info = widget.mediaInfo;
    final w = widget.plan.targetWidth;
    final h = widget.plan.targetHeight;
    final size = w > 0 && h > 0 ? '$w×$h' : 'original size';
    final encodeLabel = _isVideo ? 'Encoding H.264 for WhatsApp' : 'Converting to JPEG';

    return PreparingView(
      thumbPath: _isVideo ? info.thumbnailPath : info.filePath,
      isVideo: _isVideo,
      title: encodeLabel,
      subtitle: _isVideo ? 'For WhatsApp · H.264 · $size' : 'For WhatsApp · JPEG · $size',
      steps: [_isVideo ? 'Reading video' : 'Reading photo', encodeLabel, 'Checking the file'],
      stageIndex: _stageIndex,
      progress: _progress > 0 ? _progress : null,
      onCancel: _cancel,
    );
  }

  Widget _buildError(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error, size: 44),
        const SizedBox(height: AppSpacing.lg),
        Text(
          _errorMessage ?? 'Something went wrong',
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        const Spacer(flex: 4),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: PrimaryButton(label: 'Choose another file', onPressed: () => Navigator.of(context).pop()),
        ),
      ],
    );
  }
}
