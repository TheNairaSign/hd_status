import 'package:flutter/material.dart';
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

  runApp(const HdStatusApp());
}
