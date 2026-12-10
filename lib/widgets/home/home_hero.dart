import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Home's opening block: a time-of-day greeting, the big question, and — when
/// WhatsApp is connected — a ring showing how much of the 24-hour window
/// that lets HD Status message the user is left.
class HomeHero extends StatelessWidget {
  const HomeHero({super.key, required this.linked, required this.windowRemaining, this.now});

  final bool linked;
  final Duration windowRemaining;

  /// For tests; defaults to the current time.
  final DateTime? now;

  static String greeting(DateTime t) => t.hour < 12
      ? 'Good morning'
      : t.hour < 17
          ? 'Good afternoon'
          : 'Good evening';

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting(now ?? DateTime.now()).toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: palette.secondaryText,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'What are we posting today?',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 32, height: 1.04),
              ),
            ],
          ),
        ),
        if (linked) ...[
          const SizedBox(width: AppSpacing.lg),
          WindowRing(remaining: windowRemaining),
        ],
      ],
    );
  }
}

/// Ring filled by the share of WhatsApp's 24-hour window still left, with
/// the hours (or minutes) in the middle.
class WindowRing extends StatelessWidget {
  const WindowRing({super.key, required this.remaining, this.size = 68});

  final Duration remaining;
  final double size;

  static const _window = Duration(hours: 24);

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    final share = (remaining.inSeconds / _window.inSeconds).clamp(0.0, 1.0);
    final label = remaining.inHours >= 1 ? '${remaining.inHours}h' : '${math.max(0, remaining.inMinutes)}m';
    final open = remaining > Duration.zero;
    return Semantics(
      label: open ? 'WhatsApp connected, $label left before it pauses' : 'WhatsApp connection paused',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(share: share, track: palette.border, fill: scheme.primary),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  open ? label : '0h',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 19, fontWeight: FontWeight.w800, height: 1),
                ),
                const SizedBox(height: 2),
                Text(
                  open ? 'linked' : 'paused',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: palette.secondaryText),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.share, required this.track, required this.fill});

  final double share;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (share > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * share, false, paint..color = fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.share != share || old.track != track || old.fill != fill;
}

/// Full-width segmented control (All / Videos / Photos).
class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({super.key, required this.values, required this.selected, required this.label, required this.onSelected});

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                selected: v == selected,
                button: true,
                child: Material(
                  color: v == selected ? palette.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    onTap: () => onSelected(v),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          label(v),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: v == selected ? palette.onInk : palette.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
