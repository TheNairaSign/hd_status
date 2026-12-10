import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/services/post_notification_service.dart';

void main() {
  test('shows nothing while the app is in front', () async {
    final service = PostNotificationService.instance..isInForeground = () => true;
    // Returns without touching the plugin (no platform channel in tests).
    await service.ready(inChat: true, noun: 'video');
    await service.failed('Nope');
  });
}
