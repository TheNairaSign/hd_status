import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../brand.dart';
import 'notification_icons.dart';

/// Tells the user how a post ended when they've left the app while it was
/// sending (to wait in WhatsApp, say). Nothing is shown while the app is in
/// front: the screen already says it. Uses the notification permission
/// asked for after the first WhatsApp connection.
class PostNotificationService {
  PostNotificationService._();
  static final instance = PostNotificationService._();

  static const _id = 4202;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'post_status',
      'HD post updates',
      channelDescription: 'When a post you left sending is in your WhatsApp chat, or failed.',
      largeIcon: kNotificationLargeIcon,
      color: kNotificationColor,
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Overridable for tests.
  @visibleForTesting
  bool Function() isInForeground =
      () => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<bool> _init() async {
    if (_ready) return true;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(kNotificationSmallIcon),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Post notifications unavailable: $e');
    }
    return _ready;
  }

  /// The post (or run of clips) was sent. [inChat] once WhatsApp has
  /// confirmed delivery; before that the wording says it's on its way.
  Future<void> ready({required bool inChat, required String noun}) {
    final plural = noun == 'clips';
    final be = plural ? 'are' : 'is';
    final it = plural ? 'them' : 'it';
    return _show(
      inChat ? 'Your HD $noun $be in your chat' : 'Your HD $noun $be on the way',
      inChat
          ? 'Open WhatsApp and forward $it to your Status.'
          : "${plural ? "They'll" : "It'll"} be in your WhatsApp chat with $kChatName in a moment.",
    );
  }

  Future<void> failed(String message) => _show("Your HD post didn't go through", message);

  /// Removes the notification, e.g. once the user is back in the app.
  Future<void> clear() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _id);
    } catch (_) {}
  }

  Future<void> _show(String title, String body) async {
    if (isInForeground()) return;
    if (!await _init()) return;
    try {
      await _plugin.show(id: _id, title: title, body: body, notificationDetails: _details);
    } catch (e) {
      debugPrint('Post notification failed: $e');
    }
  }
}
