import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/hd/hd_media.dart';
import 'package:hd_status/hd/pending_post.dart';
import 'package:hd_status/models/media_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late File video;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('pending_post_test');
    video = File('${dir.path}/clip.mp4')..writeAsBytesSync([0, 1, 2]);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  HdPostSource source({Duration? start, Duration? end, int? clip, String? caption}) => HdPostSource(
        info: MediaInfo(
          filePath: video.path,
          fileName: 'clip.mp4',
          type: MediaType.video,
          mimeType: 'video/mp4',
          width: 1080,
          height: 1920,
          duration: const Duration(seconds: 200),
          rotationDegrees: 0,
          sizeBytes: 3,
        ),
        start: start,
        end: end,
        clipNumber: clip,
        caption: caption,
      );

  test('keeps the unsent items and the next prepared upload', () async {
    final store = PendingPostStore.instance;
    await store.begin([
      source(start: Duration.zero, end: const Duration(seconds: 90), clip: 1, caption: 'hi'),
      source(start: const Duration(seconds: 90), end: const Duration(seconds: 180), clip: 2),
    ]);
    await store.sent(0);
    final prepared = File('${dir.path}/prepared.mp4')..writeAsBytesSync([9]);
    await store.prepared(PreparedMedia(path: prepared.path, contentType: 'video/mp4', sizeBytes: 1));
    await store.uploaded('uploads/abc');

    final loaded = await store.load();
    expect(loaded, isNotNull);
    expect(loaded!.remaining.length, 1);
    expect(loaded.remaining.single.clipNumber, 2);
    expect(loaded.remaining.single.start, const Duration(seconds: 90));
    expect(loaded.prepared?.path, prepared.path);
    expect(loaded.objectKey, 'uploads/abc');
  });

  test('sending an item drops its prepared file and upload', () async {
    final store = PendingPostStore.instance;
    await store.begin([source(), source()]);
    final prepared = File('${dir.path}/p.mp4')..writeAsBytesSync([9]);
    await store.prepared(PreparedMedia(path: prepared.path, contentType: 'video/mp4', sizeBytes: 1));
    await store.uploaded('uploads/x');
    await store.sent(0);

    final loaded = await store.load();
    expect(loaded!.prepared, isNull);
    expect(loaded.objectKey, isNull);
  });

  test('nothing to offer once everything was sent, cleared, or the file is gone', () async {
    final store = PendingPostStore.instance;
    await store.begin([source(caption: 'only')]);
    await store.sent(0);
    expect(await store.load(), isNull);

    await store.begin([source()]);
    await store.clear();
    expect(await store.load(), isNull);

    await store.begin([source()]);
    video.deleteSync();
    expect(await store.load(), isNull);
  });
}
