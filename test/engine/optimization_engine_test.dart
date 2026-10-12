import 'package:flutter_test/flutter_test.dart';

import 'package:hd_status/engine/optimization_engine.dart';
import 'package:hd_status/models/encoding_plan.dart';
import 'package:hd_status/models/media_info.dart';

MediaInfo _video({
  required int width,
  required int height,
  String mimeType = 'video/mp4',
  int sizeBytes = 5 * 1024 * 1024,
  int durationSeconds = 30,
  int rotationDegrees = 0,
}) {
  return MediaInfo(
    filePath: '/tmp/in.mp4',
    fileName: 'in.mp4',
    type: MediaType.video,
    mimeType: mimeType,
    width: width,
    height: height,
    duration: Duration(seconds: durationSeconds),
    rotationDegrees: rotationDegrees,
    sizeBytes: sizeBytes,
  );
}

MediaInfo _image({
  required int width,
  required int height,
  String mimeType = 'image/jpeg',
  int sizeBytes = 500 * 1024,
}) {
  return MediaInfo(
    filePath: '/tmp/in.jpg',
    fileName: 'in.jpg',
    type: MediaType.image,
    mimeType: mimeType,
    width: width,
    height: height,
    duration: null,
    rotationDegrees: 0,
    sizeBytes: sizeBytes,
  );
}

void main() {
  final engine = OptimizationEngine();

  test('mp4 under the size ceiling passes through untouched', () {
    final plan = engine.plan(_video(width: 1080, height: 1920));
    expect(plan.action, EncodingAction.passthrough);
  });

  test('4K mp4 under the ceiling passes through — never downscaled', () {
    final plan = engine.plan(_video(width: 3840, height: 2160));
    expect(plan.action, EncodingAction.passthrough);
  });

  test('small mp4 passes through — never upscaled', () {
    final plan = engine.plan(_video(width: 400, height: 300));
    expect(plan.action, EncodingAction.passthrough);
  });

  test('non-mp4 container is re-encoded at its NATIVE resolution', () {
    final plan = engine.plan(_video(width: 1080, height: 1920, mimeType: 'video/quicktime'));
    expect(plan.action, EncodingAction.reencode);
    expect((plan.targetWidth, plan.targetHeight), (1080, 1920));
  });

  test('small non-mp4 video is re-encoded at its own size, not upscaled', () {
    final plan = engine.plan(_video(width: 400, height: 300, mimeType: 'video/quicktime'));
    expect(plan.action, EncodingAction.reencode);
    expect((plan.targetWidth, plan.targetHeight), (400, 300));
  });

  test('over-size-ceiling file is re-encoded at its NATIVE resolution', () {
    final plan = engine.plan(_video(width: 1080, height: 1920, sizeBytes: 30 * 1024 * 1024));
    expect(plan.action, EncodingAction.reencode);
    expect((plan.targetWidth, plan.targetHeight), (1080, 1920));
  });

  test('portrait clip stored landscape with a 90 degree tag keeps its DISPLAY orientation', () {
    // Displays 720x1280 but the probe reports 1280x720 + rotation 90.
    final plan = engine.plan(_video(width: 1280, height: 720, rotationDegrees: 90, mimeType: 'video/quicktime'));
    expect(plan.action, EncodingAction.reencode);
    expect((plan.targetWidth, plan.targetHeight), (720, 1280));
  });

  test('odd dimensions are rounded down to even for the encoder', () {
    final plan = engine.plan(_video(width: 721, height: 1281, mimeType: 'video/quicktime'));
    expect((plan.targetWidth, plan.targetHeight), (720, 1280));
  });

  test('any JPEG passes through untouched, large or small', () {
    expect(engine.plan(_image(width: 4000, height: 3000)).action, EncodingAction.passthrough);
    expect(engine.plan(_image(width: 800, height: 600)).action, EncodingAction.passthrough);
  });

  test('non-jpeg image is re-encoded at its NATIVE resolution, not upscaled', () {
    final plan = engine.plan(_image(width: 800, height: 600, mimeType: 'image/png'));
    expect(plan.action, EncodingAction.reencode);
    expect((plan.targetWidth, plan.targetHeight), (800, 600));
  });
}
