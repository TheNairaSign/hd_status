# Release builds

Build-time settings, with the values from the November 2026 AdMob and
RevenueCat handoffs. Everything below is public SDK configuration. Never put
the RevenueCat webhook secret, Railway credentials or any backend secret in
the app.

## Defaults (no flags)

| Setting | Default | Note |
| --- | --- | --- |
| `HD_API_BASE_URL` | `https://wa-status-backend-production-eb9a.up.railway.app` | Kept at the product owner's request |
| `HD_DEV_ROUTES` | `true` (all builds) | **Temporary**, at the product owner's request. Calls `/dev/inbound` and `/dev/ad-reward` |
| `ADMOB_REWARDED_UNIT_ID` | Google's sample unit for the platform | Android `…/5224354917`, iOS `…/1712485313` |
| AdMob App ID | Debug: Google sample. Release/Profile: HD Status's own | Android `-PadmobAppId` overrides; iOS uses `GAD_APPLICATION_ID` in `ios/Flutter/*.xcconfig` |
| `RC_ANDROID_API_KEY` / `RC_IOS_API_KEY` | empty | Purchases are off. A `test_` key is ignored in release builds (the SDK would close the app) |

## Tester build (current dev backend)

```bash
flutter build apk --release
```

## Store / real-verification builds

These turn the dev helpers off and point at the agreed backend. Real AdMob
SSV and RevenueCat webhooks only work this way.

Android:

```bash
flutter build appbundle --release \
  --dart-define=HD_API_BASE_URL=https://hd-status-2085.up.railway.app \
  --dart-define=HD_DEV_ROUTES=false \
  --dart-define=ADMOB_REWARDED_UNIT_ID=ca-app-pub-6849190906675406/7080562947 \
  --dart-define=RC_ANDROID_API_KEY=goog_REPLACE_ME
```

The Android AdMob App ID (`ca-app-pub-6849190906675406~3920047132`) is already
the release default.

iOS:

```bash
flutter build ipa --release \
  --dart-define=HD_API_BASE_URL=https://hd-status-2085.up.railway.app \
  --dart-define=HD_DEV_ROUTES=false \
  --dart-define=ADMOB_REWARDED_UNIT_ID=ca-app-pub-6849190906675406/9287923884 \
  --dart-define=RC_IOS_API_KEY=appl_REPLACE_ME
```

The iOS AdMob App ID (`ca-app-pub-6849190906675406~7970972781`) is set in
`ios/Flutter/Release.xcconfig`.

## Still blocking a store release

- **`HD_DEV_ROUTES` defaults to `true`.** Pass `false` (above), or set the
  default back to `kDebugMode` in `lib/api/api_config.dart`.
- **Placeholder app IDs:** `com.example.hd_status` (Android) and
  `com.example.hdStatus` (iOS). Google Play rejects `com.example`, and the ID
  can't change after the first upload.
- **Signing:** release is signed with the debug key (`android/app/build.gradle.kts`).
- **RevenueCat keys:** no real `goog_` / `appl_` keys yet. The RevenueCat
  project only has a Test Store until the store apps exist.
- **AdMob privacy messages** must be set up in the AdMob dashboard for the
  consent form (UMP) to show anything.
- **iOS ATT:** the app doesn't request App Tracking Transparency. Check
  whether ATT is needed given the AdMob privacy setup, and review the SDK
  privacy manifests in the archive.
