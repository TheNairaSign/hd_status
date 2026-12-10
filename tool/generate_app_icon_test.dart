// Draws the HD Status launcher icon and writes every Android/iOS size.
//
// Run from the project root (not part of the normal test suite):
//   flutter test tool/generate_app_icon_test.dart
//
// The mark: a coral ring with a gap at the top (a WhatsApp Status ring) around
// "HD" in Bricolage Grotesque ExtraBold, white on near-black.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ink = Color(0xFF18181B);
const _coral = Color(0xFFF07050);
const _white = Color(0xFFFFFFFF);

/// Paints the mark centred in a [size] square. [markScale] is the ring's
/// diameter as a share of the square; [background] null leaves it clear.
void _paint(Canvas canvas, double size, {required double markScale, Color? background, double cornerRadius = 0}) {
  if (background != null) {
    final rect = Rect.fromLTWH(0, 0, size, size);
    final paint = Paint()..color = background;
    if (cornerRadius > 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius)), paint);
    } else {
      canvas.drawRect(rect, paint);
    }
  }
  final c = Offset(size / 2, size / 2);
  final d = size * markScale;
  final stroke = d * 0.085;
  final ring = Rect.fromCircle(center: c, radius: d / 2 - stroke / 2);
  const gap = 0.55; // radians of open ring at the top
  canvas.drawArc(
    ring,
    -math.pi / 2 + gap / 2,
    math.pi * 2 - gap,
    false,
    Paint()
      ..color = _coral
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round,
  );
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center))
    ..pushStyle(ui.TextStyle(
      color: _white,
      fontFamily: 'IconDisplay',
      fontWeight: FontWeight.w800,
      fontSize: d * 0.42,
      letterSpacing: -d * 0.012,
    ))
    ..addText('HD');
  final paragraph = builder.build()..layout(ui.ParagraphConstraints(width: size));
  canvas.drawParagraph(paragraph, Offset(0, c.dy - paragraph.height / 2 - d * 0.01));
}

Future<void> _write(String path, int px, void Function(Canvas, double) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder), px.toDouble());
  final image = await recorder.endRecording().toImage(px, px);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(path)..createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('generate app icons', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('IconDisplay')
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/BricolageGrotesque-ExtraBold.ttf').readAsBytesSync())));
      await loader.load();

      const res = 'android/app/src/main/res';
      const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
      for (final e in densities.entries) {
        // Legacy (pre-Android 8) icon: 48 dp rounded square.
        final legacy = (48 * e.value).round();
        await _write('$res/mipmap-${e.key}/ic_launcher.png', legacy,
            (c, s) => _paint(c, s, markScale: 0.70, background: _ink, cornerRadius: s * 0.22));
        // Adaptive foreground: 108 dp, mark inside the 66 dp safe zone.
        final fg = (108 * e.value).round();
        await _write('$res/mipmap-${e.key}/ic_launcher_foreground.png', fg, (c, s) => _paint(c, s, markScale: 0.52));
      }

      const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
      const iosSizes = {
        'Icon-App-1024x1024@1x.png': 1024, 'Icon-App-20x20@1x.png': 20, 'Icon-App-20x20@2x.png': 40,
        'Icon-App-20x20@3x.png': 60, 'Icon-App-29x29@1x.png': 29, 'Icon-App-29x29@2x.png': 58,
        'Icon-App-29x29@3x.png': 87, 'Icon-App-40x40@1x.png': 40, 'Icon-App-40x40@2x.png': 80,
        'Icon-App-40x40@3x.png': 120, 'Icon-App-60x60@2x.png': 120, 'Icon-App-60x60@3x.png': 180,
        'Icon-App-76x76@1x.png': 76, 'Icon-App-76x76@2x.png': 152, 'Icon-App-83.5x83.5@2x.png': 167,
      };
      // iOS masks the corners itself and rejects transparency: full square.
      for (final e in iosSizes.entries) {
        await _write('$ios/${e.key}', e.value, (c, s) => _paint(c, s, markScale: 0.70, background: _ink));
      }
    });
  });
}
