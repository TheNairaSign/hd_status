import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'hd_widgets.dart';

/// Inline player for the selected video (or one clip of it): tap to play or
/// pause, mute toggle, and a scrubbable progress bar. When [start]/[end]
/// are given, playback stays inside that range and loops back to [start].
/// Falls back to the still thumbnail if the video can't be opened.
class VideoPreview extends StatefulWidget {
  const VideoPreview({
    super.key,
    required this.path,
    this.thumbnailPath,
    this.start,
    this.end,
    this.borderRadius = 20,
  });

  final String path;
  final String? thumbnailPath;
  final Duration? start;
  final Duration? end;
  final double borderRadius;

  @override
  State<VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<VideoPreview> {
  late final VideoPlayerController _controller;
  Timer? _ticker;
  bool _ready = false;
  bool _failed = false;
  bool _muted = false;

  Duration get _start => widget.start ?? Duration.zero;
  Duration get _end {
    final total = _controller.value.duration;
    final end = widget.end;
    return end == null || end > total ? total : end;
  }

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.path));
    _controller.initialize().then((_) async {
      if (!mounted) return;
      await _controller.seekTo(_start);
      setState(() => _ready = true);
    }).catchError((Object _) {
      if (mounted) setState(() => _failed = true);
    });
    // Range end + UI refresh. The controller's own listener fires too
    // rarely to stop accurately at a clip boundary.
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _tick() {
    if (!mounted || !_ready) return;
    final v = _controller.value;
    if (v.isPlaying && v.position >= _end) {
      _controller.seekTo(_start);
    }
    setState(() {});
  }

  void _toggle() {
    if (!_ready) return;
    if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      if (_controller.value.position >= _end) _controller.seekTo(_start);
      _controller.play();
    }
    setState(() {});
  }

  void _toggleMute() {
    _muted = !_muted;
    _controller.setVolume(_muted ? 0 : 1);
    setState(() {});
  }

  void _seekTo(double fraction) {
    final span = _end - _start;
    _controller.seekTo(_start + span * fraction.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    if (_failed || !_ready) {
      return ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Not MediaThumb: it sizes its cache from a finite size.
            if (widget.thumbnailPath != null && File(widget.thumbnailPath!).existsSync())
              Image.file(File(widget.thumbnailPath!), fit: BoxFit.cover, cacheWidth: 900)
            else
              const ColoredBox(color: Colors.black),
            Center(
              child: _failed
                  ? const Icon(Icons.play_disabled_rounded, color: Colors.white70, size: 36)
                  : const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
            ),
          ],
        ),
      );
    }

    final v = _controller.value;
    final span = (_end - _start).inMilliseconds;
    final pos = (v.position - _start).inMilliseconds.clamp(0, span <= 0 ? 0 : span);
    final fraction = span <= 0 ? 0.0 : pos / span;

    return ClipRRect(
      borderRadius: radius,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: _toggle,
              child: Center(
                child: AspectRatio(
                  aspectRatio: v.aspectRatio == 0 ? 9 / 16 : v.aspectRatio,
                  child: VideoPlayer(_controller),
                ),
              ),
            ),
            if (!v.isPlaying)
              IgnorePointer(
                child: Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 18, 4, 4),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.55)],
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      '${formatClock(Duration(milliseconds: pos))} / ${formatClock(Duration(milliseconds: span))}',
                      style: monoStyle(context, size: 11, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                          overlayShape: SliderComponentShape.noOverlay,
                          activeTrackColor: Colors.white,
                          inactiveTrackColor: Colors.white.withValues(alpha: 0.3),
                          thumbColor: Colors.white,
                        ),
                        child: Slider(value: fraction.toDouble(), onChanged: _seekTo),
                      ),
                    ),
                    IconButton(
                      onPressed: _toggleMute,
                      tooltip: _muted ? 'Unmute' : 'Mute',
                      icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 20),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
