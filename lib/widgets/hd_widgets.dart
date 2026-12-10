import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Metadata line, e.g. "Video · 0:24 · 48 MB": body font with tabular
/// figures, so changing numbers (progress, sizes) don't jitter.
TextStyle monoStyle(BuildContext context, {double size = 13, Color? color, FontWeight? weight}) {
  return TextStyle(
    fontFamily: AppFonts.body,
    fontSize: size,
    fontWeight: weight ?? FontWeight.w600,
    color: color ?? context.appPalette.secondaryText,
    fontFeatures: const [FontFeature.tabularFigures()],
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.button)),
          textStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 15, fontWeight: FontWeight.w800),
          backgroundColor: Colors.transparent,
        ),
        child: Text(label),
      ),
    );
  }
}

/// Square back button in place of an app bar.
class BackLink extends StatelessWidget {
  const BackLink({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: SquareIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onPressed: onTap ?? () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

/// 44 dp rounded-square icon button with a hairline border (back, close).
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        fixedSize: const Size(kMinTouchTarget, kMinTouchTarget),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: context.appPalette.border),
        ),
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
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: borderColor ?? context.appPalette.border),
      ),
      child: child,
    );
  }
}

/// Notice card with an info mark (Long video "This will use 4 HD posts").
class WarnCard extends StatelessWidget {
  const WarnCard({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return HdCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: AppSpacing.xs),
                Text(body, style: TextStyle(color: context.appPalette.secondaryText, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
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
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: palette.success, shape: BoxShape.circle),
          child: Icon(Icons.check_rounded, size: 12, color: palette.onInk),
        ),
      StepMark.active => Container(
          width: 18,
          height: 18,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: primary, width: 2)),
          child: DecoratedBox(decoration: BoxDecoration(color: primary, shape: BoxShape.circle)),
        ),
      StepMark.pending => Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: palette.border, width: 2)),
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
                fontWeight: state == StepMark.pending ? FontWeight.w500 : FontWeight.w700,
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
      color: context.appPalette.media,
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

/// One stage of an [HdTimeline].
class TimelineStage {
  const TimelineStage(this.title, this.note);

  final String title;

  /// One line under the title (what's happening / what happened).
  final String note;
}

/// Vertical list of numbered stages joined by a line: finished stages show a
/// green check, the active one is filled with the accent (with an optional
/// progress bar under it), later ones are outlined.
class HdTimeline extends StatelessWidget {
  const HdTimeline({
    super.key,
    required this.stages,
    required this.activeIndex,
    this.activeProgress,
    this.showActiveProgress = true,
  });

  final List<TimelineStage> stages;

  /// Stages before this are done; `stages.length` means all done.
  final int activeIndex;

  /// 0..1 for the active stage, or null for indeterminate.
  final double? activeProgress;
  final bool showActiveProgress;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (var i = 0; i < stages.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 32,
                  child: Column(
                    children: [
                      _TimelineDot(number: i + 1, done: i < activeIndex, active: i == activeIndex),
                      if (i < stages.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            constraints: const BoxConstraints(minHeight: 18),
                            color: i < activeIndex ? palette.success : palette.border,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: 5, bottom: i < stages.length - 1 ? 18 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stages[i].title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: i <= activeIndex ? scheme.onSurface : palette.secondaryText,
                          ),
                        ),
                        if (stages[i].note.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(stages[i].note, style: monoStyle(context, size: 13)),
                        ],
                        if (i == activeIndex && showActiveProgress) ...[
                          const SizedBox(height: AppSpacing.sm),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(value: activeProgress, minHeight: 6),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TimelineDot extends StatelessWidget {
  const _TimelineDot({required this.number, required this.done, required this.active});

  final int number;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    final Color fill = done ? palette.success : (active ? scheme.primary : Colors.transparent);
    final Color line = done ? palette.success : (active ? scheme.primary : palette.border);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: line, width: 2)),
      alignment: Alignment.center,
      child: done
          ? Icon(Icons.check_rounded, size: 16, color: palette.onInk)
          : Text(
              '$number',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: active ? scheme.onPrimary : palette.secondaryText,
              ),
            ),
    );
  }
}

/// Small header for timeline screens: the media thumbnail with a label and
/// a one-line destination under it.
class TimelineMediaHeader extends StatelessWidget {
  const TimelineMediaHeader({super.key, required this.thumbPath, required this.isVideo, required this.label, required this.detail});

  final String? thumbPath;
  final bool isVideo;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        MediaThumb(path: thumbPath, size: 52, isVideo: isVideo, radius: 16),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Big two-line screen headline in the display face.
class DisplayHeadline extends StatelessWidget {
  const DisplayHeadline(this.text, {super.key, this.size = 36, this.textAlign});

  final String text;
  final double size;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: textAlign,
      style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: size, height: 1.02),
    );
  }
}

/// The "Preparing" screen body for the on-device Processing screen: media
/// header, headline, and the given [steps] as a timeline with a Cancel
/// button.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xl),
        TimelineMediaHeader(thumbPath: thumbPath, isVideo: isVideo, label: isVideo ? 'Video' : 'Photo', detail: subtitle),
        const SizedBox(height: 28),
        DisplayHeadline(title, size: 32),
        const SizedBox(height: 28),
        Expanded(
          child: SingleChildScrollView(
            child: HdTimeline(
              stages: [for (final s in steps) TimelineStage(s, '')],
              activeIndex: stageIndex,
              activeProgress: progress,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: OutlineActionButton(label: 'Cancel', onPressed: onCancel),
        ),
      ],
    );
  }
}

/// Large-title header used in place of a Material app bar: the square back
/// button with the page title under it in the display face.
class HdTitleBar extends StatelessWidget implements PreferredSizeWidget {
  const HdTitleBar({super.key, required this.title});

  final String title;

  @override
  Size get preferredSize => const Size.fromHeight(124);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.sm, AppSpacing.screenPadding, AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const BackLink(),
            const SizedBox(height: AppSpacing.sm),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 30, height: 1.05),
            ),
          ],
        ),
      ),
    );
  }
}
