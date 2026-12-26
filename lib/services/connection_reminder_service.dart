import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../api/api_models.dart';
import 'notification_icons.dart';

/// A local notification shortly before the WhatsApp 24-hour window closes,
/// so users can reconnect before a post fails instead of in the middle of
/// one. Rescheduled from every session refresh (each inbound message moves
/// the window), cancelled when the phone is unlinked.
class ConnectionReminderService {
  ConnectionReminderService._();
  static final instance = ConnectionReminderService._();

  static const _notificationId = 4201;
  static const _lead = Duration(hours: 2);
  static const _askedKey = 'reminder_permission_asked';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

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
      debugPrint('Reminder notifications unavailable: $e');
    }
    return _ready;
  }

  /// Asks for notification permission once, right after the user first
  /// connects WhatsApp (when the reminder obviously makes sense).
  Future<void> askPermissionOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_askedKey) ?? false) return;
      if (!await _init()) return;
      await prefs.setBool(_askedKey, true);
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true);
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }
  }

  /// Schedules (or replaces, or cancels) the reminder for [session].
  Future<void> sync(Session session) async {
    if (!await _init()) return;
    try {
      final expires = session.user?.windowExpiresAt;
      final remindAt = expires?.subtract(_lead);
      if (!session.linked || !session.windowOpen || remindAt == null || !remindAt.isAfter(DateTime.now())) {
        await _plugin.cancel(id: _notificationId);
        return;
      }
      await _plugin.zonedSchedule(
        id: _notificationId,
        title: 'HD posting pauses in 2 hours',
        body: 'Tap to send us a quick message and keep posting in HD.',
        // An absolute instant: UTC avoids needing the device's zone name.
        scheduledDate: tz.TZDateTime.from(remindAt.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'connection_reminder',
            'WhatsApp connection reminders',
            channelDescription: 'A reminder before your 24-hour WhatsApp connection pauses.',
            largeIcon: kNotificationLargeIcon,
            color: kNotificationColor,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        // Inexact is fine for a reminder and needs no exact-alarm permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('Scheduling the connection reminder failed: $e');
    }
  }
}
