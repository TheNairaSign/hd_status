import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/services/incoming_share_service.dart';

void main() {
  test('parses a shared file map', () {
    final f = SharedFile.fromMap({'path': '/c/incoming/1_0_a.mp4', 'name': 'a.mp4', 'mimeType': 'video/mp4'});
    expect(f?.path, '/c/incoming/1_0_a.mp4');
    expect(f?.name, 'a.mp4');
    expect(f?.mimeType, 'video/mp4');
  });

  test('falls back to the file name and rejects entries without a path', () {
    expect(SharedFile.fromMap({'path': '/c/incoming/x.jpg'})?.name, 'x.jpg');
    expect(SharedFile.fromMap({'name': 'x.jpg'}), isNull);
    expect(SharedFile.fromMap({'path': ''}), isNull);
    expect(SharedFile.fromMap('nope'), isNull);
  });

  test('a share that arrives before Home listens is kept for takePending', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final service = IncomingShareService.instance;
    const channel = MethodChannel('com.example.hd_status/incoming_share');
    // No native side in tests: takePending gets an empty launch share.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => const []);
    addTearDown(() => binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    const codec = StandardMethodCodec();
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      'com.example.hd_status/incoming_share',
      codec.encodeMethodCall(const MethodCall('shared', [
        {'path': '/cache/incoming/a.mp4', 'name': 'a.mp4', 'mimeType': 'video/mp4'},
      ])),
      (_) {},
    );
    final pending = await service.takePending();
    expect(pending.map((f) => f.path), ['/cache/incoming/a.mp4']);
    expect(await service.takePending(), isEmpty);
  });
}
