import 'dart:io';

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
    // defaultValue: 'https://wa-status-backend-production-eb9a.up.railway.app',
    defaultValue: "https://hdstatus-api.deployden.dev"
  );

  /// RevenueCat public SDK key for Android. Empty → purchases are disabled
  /// and the paywall says so instead of crashing on an unconfigured SDK.
  static const revenueCatAndroidKey = String.fromEnvironment('RC_ANDROID_API_KEY');

  /// RevenueCat public SDK key for iOS (App Store `appl_…` key). Empty →
  /// purchases are disabled on iOS.
  static const revenueCatIosKey = String.fromEnvironment('RC_IOS_API_KEY');

  /// Apple's subscription management page, for iOS builds.
  static const appleSubscriptionsUrl = 'https://apps.apple.com/account/subscriptions';

  /// Rewarded ad unit. Set ADMOB_REWARDED_UNIT_ID per platform for store
  /// builds (full IDs in docs/RELEASE_BUILD.md). Without it, each platform
  /// uses Google's own sample unit: those never fire the AdMob SSV callback
  /// to our backend, so with [devRoutes] on the app calls POST
  /// /dev/ad-reward instead (spec §11.2).
  static String get rewardedAdUnitId {
    const override = String.fromEnvironment('ADMOB_REWARDED_UNIT_ID');
    if (override.isNotEmpty) return override;
    return Platform.isIOS
        ? 'ca-app-pub-3940256099942544/1712485313'
        : 'ca-app-pub-3940256099942544/5224354917';
  }

  /// The backend's DEV_ROUTES (/dev/inbound, /dev/ad-reward), spec §11.
  ///
  /// The dev backend doesn't receive Meta's webhook, so connecting goes
  /// through POST /dev/inbound and ad rewards through POST /dev/ad-reward.
  ///
  /// TEMPORARILY ON FOR EVERY BUILD, release included, at the product
  /// owner's request (2026-10-15) while testing against the dev backend.
  /// Turn it back off (defaultValue: kDebugMode) before any store build, or
  /// build with --dart-define=HD_DEV_ROUTES=false.
  static const devRoutes = bool.fromEnvironment('HD_DEV_ROUTES', defaultValue: true);

  /// Google Play's subscription management page (spec §9: remind
  /// subscribers to cancel in the store).
  static const playSubscriptionsUrl = 'https://play.google.com/store/account/subscriptions';
}
