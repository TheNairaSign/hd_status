import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../theme/app_theme.dart';

export '../../brand.dart';

/// Draws the TrueRes mark centred in a [size] square: the name stacked in
/// two lines, "True" in white over "Res" in coral, in the display face
/// (Bricolage Grotesque ExtraBold), inside a ring of three Status segments,
/// two unopened (coral) and one opened (faded). Shared by the launcher-icon
/// generator (tool/generate_app_icon_test.dart) and [TrueResLogo], so the
/// icon and the in-app logo are always the same drawing.
///
/// [markScale] is the ring's outer diameter as a share of the square; the
/// wordmark scales with it. [background] null leaves the square clear
/// (adaptive-icon foreground, splash).
void paintTrueResMark(
  Canvas canvas,
  double size, {
  required String fontFamily,
  double markScale = 0.80,
  Color? background,
  double cornerRadius = 0,
  Color topColor = kBrandWhite,
  Color bottomColor = kBrandCoral,
  Color pixelColor = kBrandWhite,
  Color unopenedColor = kBrandCoral,
  // Translucent, so it also stays fainter in Android's one-colour themed icon.
  Color openedColor = const Color(0x59FFFFFF),
}) {
  if (background != null) {
    final rect = Rect.fromLTWH(0, 0, size, size);
    final paint = Paint()..color = background;
    if (cornerRadius > 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius)), paint);
    } else {
      canvas.drawRect(rect, paint);
    }
  }

  // Three segments from 12 o'clock, clockwise: the first is opened.
  final diameter = size * markScale;
  final stroke = diameter * 0.055;
  final radius = (diameter - stroke) / 2;
  const third = math.pi * 2 / 3;
  // Visible gap plus the round caps, which extend past each arc's ends.
  final gap = stroke * 2 / radius;
  for (var i = 0; i < 3; i++) {
    canvas.drawArc(
      Rect.fromCircle(center: Offset(size / 2, size / 2), radius: radius),
      -math.pi / 2 + third * i + gap / 2,
      third - gap,
      false,
      Paint()
        ..color = i == 0 ? openedColor : unopenedColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  final fontSize = diameter * 0.30;
  TextPainter line(String text, Color color) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontFamily: fontFamily,
            fontWeight: FontWeight.w800,
            fontSize: fontSize,
            height: 1,
            letterSpacing: -fontSize * 0.03,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  final top = line('True', topColor);
  final bottom = line('Res', bottomColor);
  // Both lines share the left edge of the wider one ("True"), and the pair
  // is centred as a block.
  final lineStep = fontSize * 0.98;
  final x = (size - top.width) / 2;
  final y = size / 2 - lineStep + fontSize * 0.04; // optical centre
  top.paint(canvas, Offset(x, y));
  bottom.paint(canvas, Offset(x, y + lineStep));

  // The pixel step: one crisp square after "Res", sitting on its baseline,
  // as wide as the letters' strokes.
  final pixel = fontSize * 0.19;
  final baseline = y + lineStep + bottom.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  final px = x + bottom.width + fontSize * 0.08;
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(px, baseline - pixel, pixel, pixel), Radius.circular(pixel * 0.2)),
    Paint()..color = pixelColor,
  );
}

/// The TrueRes app icon as a widget: the mark on its near-black rounded
/// square, for headers, the splash and anywhere the brand appears.
class TrueResLogo extends StatelessWidget {
  const TrueResLogo({super.key, this.size = 40}) : bare = false;

  /// The mark alone, no rounded square: for use on the ink background
  /// (splash), drawn exactly like the native launch screens' splash_logo.
  const TrueResLogo.bare({super.key, this.size = 120}) : bare = true;

  final double size;
  final bool bare;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: kAppName,
      image: true,
      child: CustomPaint(size: Size.square(size), painter: _MarkPainter(bare)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.bare);

  final bool bare;

  @override
  void paint(Canvas canvas, Size size) => bare
      ? paintTrueResMark(canvas, size.width, fontFamily: AppFonts.display, markScale: 0.90)
      : paintTrueResMark(
          canvas,
          size.width,
          fontFamily: AppFonts.display,
          background: kBrandInk,
          cornerRadius: size.width * 0.24,
        );

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.bare != bare;
}

/// Logo plus the "TrueRes" wordmark in the display face.
class TrueResLockup extends StatelessWidget {
  const TrueResLockup({super.key, this.logoSize = 36, this.fontSize = 20, this.color});

  final double logoSize;
  final double fontSize;

  /// Wordmark colour; defaults to the theme's text colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TrueResLogo(size: logoSize),
        SizedBox(width: logoSize * 0.3),
        Text(
          kAppName,
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontWeight: FontWeight.w800,
            fontSize: fontSize,
            letterSpacing: -fontSize * 0.02,
            color: color ?? Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
