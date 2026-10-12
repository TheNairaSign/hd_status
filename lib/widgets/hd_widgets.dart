import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Monospace metadata line, e.g. "Video · 0:24 · 48 MB" (HD Status 2.0
/// designs set file facts in mono to separate them from prose).
TextStyle monoStyle(BuildContext context, {double size = 13, Color? color, FontWeight? weight}) {
  return TextStyle(
    fontFamily: 'monospace',
    fontSize: size,
    fontWeight: weight,
    color: color ?? context.appPalette.secondaryText,
    letterSpacing: 0.2,
  );
}

/// Full-width outlined button — the lower-emphasis action under a
/// [PrimaryButton] in the 2.0 designs ("Go Pro…", "Post another", "Cancel").
class OutlineActionButton extends StatelessWidget {
  const OutlineActionButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: kMinTouchTarget + 8,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          backgroundColor: Theme.of(context).colorScheme.surface,
        ),
        child: Text(label),
      ),
    );
  }
}

/// The 2.0 screens' plain "Back" text link in place of an app bar.
class BackLink extends StatelessWidget {
  const BackLink({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: onTap ?? () => Navigator.of(context).maybePop(),
        style: TextButton.styleFrom(
          foregroundColor: context.appPalette.secondaryText,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          minimumSize: const Size(kMinTouchTarget, 40),
        ),
        child: const Text('Back', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
      ),
    );
  }
}

/// Bordered surface card used for quota, steps and status blocks.
class HdCard extends StatelessWidget {
  const HdCard({super.key, required this.child, this.padding = const EdgeInsets.all(AppSpacing.lg), this.color, this.borderColor});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor ?? context.appPalette.border),
      ),
      child: child,
    );
  }
}

/// Amber notice card (Long video "This will use 4 HD posts").
class WarnCard extends StatelessWidget {
  const WarnCard({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return HdCard(
      color: dark ? const Color(0xFF2A2214) : const Color(0xFFFBF1E1),
      borderColor: dark ? const Color(0xFFB98A3E) : const Color(0xFFE2B66E),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpacing.xs),
          Text(body, style: TextStyle(color: context.appPalette.secondaryText, fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }
}

enum StepMark { done, active, pending }

/// One row of a progress checklist ("Reading video", "Uploaded", …).
class StepRow extends StatelessWidget {
  const StepRow({super.key, required this.label, required this.state});

  final String label;
  final StepMark state;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final palette = context.appPalette;
    final Widget dot = switch (state) {
      StepMark.done => Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
        ),
      StepMark.active => Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: primary, width: 2)),
        ),
      StepMark.pending => Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: palette.border, width: 1.5)),
        ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          dot,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: state == StepMark.active ? FontWeight.w600 : FontWeight.w400,
                color: state == StepMark.pending ? palette.secondaryText : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small rounded media thumbnail from a local image path (or a placeholder).
class MediaThumb extends StatelessWidget {
  const MediaThumb({super.key, required this.path, this.size = 44, this.isVideo = false, this.radius = 10});

  final String? path;
  final double size;
  final bool isVideo;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = path;
    final placeholder = Container(
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
      child: Icon(isVideo ? Icons.movie_outlined : Icons.image_outlined,
          size: size * 0.45, color: context.appPalette.secondaryText),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: p == null || !File(p).existsSync()
            ? placeholder
            : Image.file(File(p),
                fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => placeholder),
      ),
    );
  }
}

/// Section heading in small caps ("CONNECTED WHATSAPP", "STEP 1").
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: color ?? context.appPalette.secondaryText,
      ),
    );
  }
}

String formatBytes(int bytes) {
  final mb = bytes / (1000 * 1000);
  if (mb >= 1000) return '${(mb / 1000).toStringAsFixed(1)} GB';
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
  return '${(bytes / 1000).toStringAsFixed(0)} KB';
}

String formatClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// "23h 59m" / "45m" for the WhatsApp window countdown.
String formatWindow(Duration d) {
  if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m';
  return '${math.max(1, d.inMinutes)}m';
}

/// The 2.0 "Preparing" screen body, shared by the HD post flow and the
/// on-device Processing screen: a tilted frame behind the thumbnail whose
/// outline fills with progress, a title + mono subtitle, a progress bar, a
/// three-step checklist and a full-width Cancel.
class PreparingView extends StatelessWidget {
  const PreparingView({
    super.key,
    required this.thumbPath,
    required this.isVideo,
    required this.title,
    required this.subtitle,
    required this.steps,
    required this.stageIndex,
    required this.progress,
    required this.onCancel,
  });

  final String? thumbPath;
  final bool isVideo;
  final String title;
  final String subtitle;
  final List<String> steps;

  /// Index into [steps] of the step in progress; earlier ones show done.
  final int stageIndex;

  /// Overall 0..1, or null for indeterminate.
  final double? progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final palette = context.appPalette;
    StepMark mark(int i) => i < stageIndex ? StepMark.done : (i == stageIndex ? StepMark.active : StepMark.pending);

    return Column(
      children: [
        const Spacer(flex: 3),
        SizedBox(
          width: 210,
          height: 190,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(
                angle: -0.26,
                child: CustomPaint(
                  size: const Size(158, 158),
                  painter: _FrameProgressPainter(
                    progress: progress ?? 0,
                    track: palette.border,
                    fill: primary,
                  ),
                ),
              ),
              MediaThumb(path: thumbPath, size: 124, isVideo: isVideo, radius: 14),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 20),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(subtitle, textAlign: TextAlign.center, style: monoStyle(context, size: 12)),
        const SizedBox(height: AppSpacing.lg),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            color: primary,
            backgroundColor: palette.border.withValues(alpha: 0.6),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (var i = 0; i < steps.length; i++) StepRow(label: steps[i], state: mark(i)),
        const Spacer(flex: 4),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: OutlineActionButton(label: 'Cancel', onPressed: onCancel),
        ),
      ],
    );
  }
}

/// Rounded-square outline: a faint track, with [progress] of its perimeter
/// traced in [fill] starting from the top-left corner, clockwise.
class _FrameProgressPainter extends CustomPainter {
  _FrameProgressPainter({required this.progress, required this.track, required this.fill});

  final double progress;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(26));
    final path = Path()..addRRect(rrect);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, stroke..color = track);
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0) return;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * p), stroke..color = fill);
    }
  }

  @override
  bool shouldRepaint(_FrameProgressPainter old) =>
      old.progress != progress || old.track != track || old.fill != fill;
}
