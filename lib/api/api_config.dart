import 'package:flutter/foundation.dart';

/// Build-time configuration for the HD Status backend and the third-party
/// SDKs it relies on. Everything is a `--dart-define` so no environment's
/// values are baked into source:
///
///   flutter run \
///     --dart-define=HD_API_BASE_URL=https://api.example.com \
///     --dart-define=RC_ANDROID_API_KEY=goog_xxx \
///     --dart-define=ADMOB_REWARDED_UNIT_ID=ca-app-pub-xxx/yyy
///
/// Defaults to the production backend. For a local backend from the
/// Android emulator, pass HD_API_BASE_URL=http://10.0.2.2:4000.
class ApiConfig {
  const ApiConfig._();

  static const baseUrl = String.fromEnvironment(
    'HD_API_BASE_URL',
    // No trailing slash: every request path starts with '/'.
    defaultValue: 'https://wa-status-backend-production-eb9a.up.railway.app',
  );

  /// RevenueCat public SDK key for Android. Empty → purchases are disabled
  /// and the paywall says so instead of crashing on an unconfigured SDK.
  static const revenueCatAndroidKey = String.fromEnvironment('RC_ANDROID_API_KEY');

  /// Defaults to Google's published test rewarded unit. Test ads never fire
  /// the AdMob SSV callback to our backend, so in debug builds with
  /// [devRoutes] on, the app calls POST /dev/ad-reward instead (spec §11.2).
  static const rewardedAdUnitId = String.fromEnvironment(
    'ADMOB_REWARDED_UNIT_ID',
    defaultValue: 'ca-app-pub-3940256099942544/5224354917',
  );

  /// The backend's DEV_ROUTES (/dev/inbound, /dev/ad-reward), spec §11.
  ///
  /// The dev backend doesn't receive Meta's webhook, so connecting goes
  /// through POST /dev/inbound and ad rewards through POST /dev/ad-reward.
  /// On by default in debug builds; off by default in release, and only
  /// turned on there for tester builds against the dev backend:
  ///   flutter build apk --release --dart-define=HD_DEV_ROUTES=true
  /// A store build must never set it.
  static const devRoutes = bool.fromEnvironment('HD_DEV_ROUTES', defaultValue: kDebugMode);

  /// Google Play's subscription management page (spec §9: remind
  /// subscribers to cancel in the store).
  static const playSubscriptionsUrl = 'https://play.google.com/store/account/subscriptions';
}
