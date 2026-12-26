import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Android notification icons, shared by every notification the app shows.
/// iOS puts the app icon on notifications by itself.
///
/// Both are named only here, so they're also listed in
/// android/app/src/main/res/raw/keep.xml for the resource shrinker.

/// Small icon: a white shape on transparent. Android draws only its alpha,
/// so the launcher icon can't be used here (it shows as a solid tile).
const kNotificationSmallIcon = 'ic_stat_trueres';

/// The full-colour app icon, shown beside the text.
const kNotificationLargeIcon = DrawableResourceAndroidBitmap('ic_notification_large');

/// Tint behind/on the small icon: the deep coral, for contrast with white.
const kNotificationColor = Color(0xFFBF4019);
