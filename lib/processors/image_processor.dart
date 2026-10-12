import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Re-encode, strip GPS EXIF, bake in orientation — the
/// pure-Dart image half of the pipeline (Product Brief: images stay in
/// Dart, video stays native). Writes into `<cacheDir>/share/`, the one
/// directory exposed through the Android FileProvider
/// (file_provider_paths.xml), since that's where every share-ready output
/// needs to live regardless of which pipeline produced it.
///
/// Never resizes: WhatsApp compresses whatever it's handed on the phone, so
/// a different resolution can't improve the result, and upscaling only adds
/// invented pixels and a bigger file. Output keeps the source resolution.
class ImageProcessor {
  Future<String> optimize(String sourcePath, {int quality = 97}) async {
    // Path is resolved here (needs the path_provider plugin channel, which
    // only works reliably on the root isolate) and handed to the isolate as
    // a plain string — the actual decode/resize/encode below is pure Dart +
    // dart:io, which is why it's safe to run via compute().
    final tempDir = await getTemporaryDirectory();
    final shareDir = Directory(p.join(tempDir.path, 'share'));
    if (!shareDir.existsSync()) shareDir.createSync(recursive: true);
    final outPath = p.join(shareDir.path, 'hd_status_${DateTime.now().millisecondsSinceEpoch}.jpg');

    return compute(
      _processImage,
      _ImageJob(sourcePath: sourcePath, outputPath: outPath, quality: quality),
    );
  }
}

class _ImageJob {
  const _ImageJob({
    required this.sourcePath,
    required this.outputPath,
    required this.quality,
  });

  final String sourcePath;
  final String outputPath;
  final int quality;
}

/// Runs on a background isolate via [compute]. Decoding a real phone photo
/// (often 4000px+) into a raw pixel buffer and re-encoding it is real
/// CPU/memory work — running it
/// synchronously on the UI isolate froze the app's animations and risked
/// Android's ANR watchdog on larger sources, which is what looked like a
/// crash. Must be a top-level function (not a closure) for `compute` to
/// hand it to another isolate.
String _processImage(_ImageJob job) {
  final bytes = File(job.sourcePath).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Unreadable or unsupported image');
  }

  // Physically rotates pixels per the EXIF orientation tag, so the output
  // doesn't depend on a viewer respecting that tag — and since we build a
  // fresh JPEG below without copying the original exif block over, GPS and
  // every other EXIF field is dropped in the same step.
  final oriented = img.bakeOrientation(decoded);

  // High quality: this is only a format conversion, and WhatsApp's own
  // pass follows, so don't spend quality on a smaller file here.
  final jpgBytes = img.encodeJpg(oriented, quality: job.quality);
  File(job.outputPath).writeAsBytesSync(jpgBytes);
  return job.outputPath;
}
