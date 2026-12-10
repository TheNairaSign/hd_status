import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'app.dart';

void main() {
  // Android's photo picker only ever offers photos and videos. Without this,
  // image_picker falls back to a generic file chooser that lists every file
  // type (APKs included). On phones without the photo picker, the same
  // request becomes a document picker limited to image/* and video/*.
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;

  _registerFontLicenses();
  runApp(const HdStatusApp());
}

/// The bundled fonts are SIL OFL 1.1; their licences ship as assets and are
/// listed on Flutter's licence page with the packages' ones.
void _registerFontLicenses() {
  const fonts = {
    'Bricolage Grotesque': 'assets/licenses/OFL-BricolageGrotesque.txt',
    'Manrope': 'assets/licenses/OFL-Manrope.txt',
  };
  LicenseRegistry.addLicense(() async* {
    for (final entry in fonts.entries) {
      yield LicenseEntryWithLineBreaks([entry.key], await rootBundle.loadString(entry.value));
    }
  });
}
