// Draws the TrueRes launcher icon and splash logo, and writes every
// Android/iOS size.
//
// Run from the project root (not part of the normal test suite):
//   flutter test tool/generate_app_icon_test.dart
//
// The mark itself is drawn by paintTrueResMark (lib/widgets/brand/
// trueres_logo.dart), the same code as the in-app logo: "True" over a coral
// "Res" in Bricolage Grotesque ExtraBold, in a three-segment Status ring.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/widgets/brand/trueres_logo.dart';

// Registered under its own name: loading it as 'Bricolage Grotesque' here
// fell back to a system font.
const _font = 'IconDisplay';

void _paint(Canvas canvas, double size, {required double markScale, Color? background, double cornerRadius = 0}) =>
    paintTrueResMark(canvas, size,
        fontFamily: _font, markScale: markScale, background: background, cornerRadius: cornerRadius);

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
      final loader = FontLoader(_font)
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/BricolageGrotesque-ExtraBold.ttf').readAsBytesSync())));
      await loader.load();

      const res = 'android/app/src/main/res';
      const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
      for (final e in densities.entries) {
        // Legacy (pre-Android 8) icon: 48 dp rounded square.
        final legacy = (48 * e.value).round();
        await _write('$res/mipmap-${e.key}/ic_launcher.png', legacy,
            (c, s) => _paint(c, s, markScale: 0.80, background: kBrandInk, cornerRadius: s * 0.22));
        // Adaptive foreground: 108 dp; the ring (63 dp) stays inside the
        // 66 dp safe circle.
        final fg = (108 * e.value).round();
        await _write('$res/mipmap-${e.key}/ic_launcher_foreground.png', fg, (c, s) => _paint(c, s, markScale: 0.58));
      }

      // Full-colour icon beside Android notifications (64 dp at xxhdpi). The
      // small icon is a hand-written vector: drawable/ic_stat_trueres.xml.
      await _write('$res/drawable-xxhdpi/ic_notification_large.png', 192,
          (c, s) => _paint(c, s, markScale: 0.85, background: kBrandInk, cornerRadius: s * 0.22));

      // iOS: one 1024 px icon per appearance; Xcode makes the smaller sizes.
      // iOS 18+ switches between them with the home-screen appearance
      // (earlier versions use the light one). iOS masks the corners itself
      // and rejects transparency, so each is a full opaque square.
      const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
      for (final f in Directory(ios).listSync().whereType<File>()) {
        if (f.path.endsWith('.png')) f.deleteSync();
      }
      // Light: ink "True", the light theme's deeper coral, on the app's off-white.
      await _write('$ios/AppIcon.png', 1024, (c, s) => paintTrueResMark(c, s,
          fontFamily: _font, background: const Color(0xFFF5F5F3),
          topColor: kBrandInk, bottomColor: const Color(0xFFBF4019), pixelColor: kBrandInk,
          unopenedColor: const Color(0xFFBF4019), openedColor: const Color(0x3818181B)));
      // Dark: the brand icon as is.
      await _write('$ios/AppIcon-Dark.png', 1024, (c, s) => _paint(c, s, markScale: 0.80, background: kBrandInk));
      // Tinted: greyscale on black; iOS colours it by brightness, so "Res"
      // in mid-grey stays distinct from the white "True" and pixel.
      await _write('$ios/AppIcon-Tinted.png', 1024, (c, s) => paintTrueResMark(c, s,
          fontFamily: _font, background: const Color(0xFF000000),
          topColor: kBrandWhite, bottomColor: const Color(0xFF9A9A9A), pixelColor: kBrandWhite,
          unopenedColor: kBrandWhite, openedColor: const Color(0xFF5A5A5A)));
      File('$ios/Contents.json').writeAsStringSync(_iosIconContents);

      // Splash logo (the mark alone, shown on near-black): Android's
      // pre-12 launch screen and iOS's LaunchScreen, 160 dp/pt square.
      for (final e in densities.entries) {
        await _write('$res/drawable-${e.key}/splash_logo.png', (160 * e.value).round(),
            (c, s) => _paint(c, s, markScale: 0.90));
      }
      const launch = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
      for (final (name, scale) in [('LaunchImage.png', 1), ('LaunchImage@2x.png', 2), ('LaunchImage@3x.png', 3)]) {
        await _write('$launch/$name', 160 * scale, (c, s) => _paint(c, s, markScale: 0.90));
      }
    });
  });
}

const _iosIconContents = '''{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon-Dark.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon-Tinted.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
''';
