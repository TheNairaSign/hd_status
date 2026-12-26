# HD Status changelog

Every improvement to the app gets an entry here: when it happened, what
changed, and how it works. Newest first.

## How to add an entry

Add a new section at the top of the history, using this template:

```markdown
## YYYY-MM-DD HH:MM ±ZZZZ · Short title
**Commit:** `abc1234` (or "uncommitted" until it is)

**What changed**
- What the user or developer will notice.

**How it works**
- The mechanism: which screens/services/files are involved and why.

**Files:** `lib/...`, `android/...`
```

- Timestamps are local time with the UTC offset. Use the commit's date once
  it's committed (`git log -1 --format=%ad --date=format:'%Y-%m-%d %H:%M %z'`).
- Larger features can get their own doc in `docs/` (like
  `SEAMLESS_POSTING.md`); link it from the entry.
- Say plainly what wasn't verified (e.g. "not yet tested on a device").

---

## 2026-12-26 04:22 +0100 · Status ring around the logo
**Commit:** uncommitted

**What changed**
- The TrueRes logo now sits inside a ring of three segments, like a contact
  with three Status posts: two unopened (coral) and one opened (faded). It's
  on the launcher icons, start screen, Welcome, Settings and the large
  notification icon. The start-screen tagline moved down to clear the ring.
- Changelog hashes now match the branch's rewritten commits.

**How it works**
- `paintTrueResMark` draws the ring; `markScale` is now the ring's diameter
  as a share of the square, and the wordmark scales with it. Our own coral is
  used rather than WhatsApp's green.
- The opened segment is translucent, so it stays fainter in Android's
  one-colour themed icon. iOS light and tinted icons have their own colours.
- On Android the ring (63 dp) fits the 66 dp safe circle.
- Checked in rendered previews; not yet seen on a device.

**Files:** `lib/widgets/brand/trueres_logo.dart`,
`lib/screens/splash_screen.dart`, `tool/generate_app_icon_test.dart`, icons

## 2026-12-24 05:52 +0100 · Proper icon on Android notifications
**Commit:** `fe0212f`

**What changed**
- Android notifications (post updates and the connection reminder) show a
  "T" with the pixel step as the small icon, tinted deep coral, and the
  full-colour TrueRes icon beside the text. Before, the icon was a blank tile.

**How it works**
- Android draws a notification's small icon from its alpha only. We passed
  `@mipmap/ic_launcher`, which is an opaque tile. The new
  `drawable/ic_stat_trueres.xml` is a white shape on transparent.
- `lib/services/notification_icons.dart` holds the icons and tint; both
  notification services use it. The large icon is written by the icon script.
- `res/raw/keep.xml` stops the release resource shrinker removing them, as
  they're named only from Dart. Checked: both are in the release APK.
- iOS is unchanged: it uses the app icon by itself.
- Analyze clean, 57 tests pass. Not yet seen on a device.

**Files:** `lib/services/notification_icons.dart`,
`lib/services/post_notification_service.dart`,
`lib/services/connection_reminder_service.dart`,
`android/app/src/main/res/`, `tool/generate_app_icon_test.dart`

## 2026-12-21 23:50 +0100 · Pixel step after the name on Home
**Commit:** `51ca350`

**What:** Home's header name "TrueRes" now ends with the logo's pixel step:
a small square on the baseline, in the theme's coral.

**How:** `lib/widgets/home/home_header.dart` draws the name as `Text.rich`
with a `WidgetSpan` (baseline-aligned) holding the square, sized like the
logo's (19% of the font size, 8% gap). Screen readers still hear just
"TrueRes" (`semanticsLabel`). Checked in a light/dark render; analyze clean,
57 tests pass.

## 2026-12-21 18:30 +0100 · Renamed to TrueRes: new logo, icons and start screen
**Commit:** `dabfaf3`

**What:** The app is now **TrueRes** (store title: "TrueRes: HD Status for
WhatsApp"). The new logo is the name stacked in two lines, "True" in white
over "Res" in coral, with a small white square (a "pixel step") on
the baseline after "Res", on near-black. It is used for the launcher icons on
both platforms, on Welcome's top bar, in Settings' footer, and on a new
start screen. Home's header shows the name alone, in the display face at
24 pt (the logo beside it repeated the same word). The start screen shows the logo on near-black with
"HD Status for WhatsApp" under it, and gets a progress line when the wait is
on the server.

**How:**
- `lib/brand.dart` holds `kAppName` and `kChatName` (the WhatsApp bot's
  display name) plus the brand colours. Every user-facing "HD Status" string
  in `lib/` now uses one of them. `kChatName` must match the bot's display
  name in Meta Business Manager: until Meta approves "TrueRes" there, set it
  back to "HD Status".
- `lib/widgets/brand/trueres_logo.dart`: `paintTrueResMark` draws the
  wordmark (Bricolage Grotesque ExtraBold). `TrueResLogo` (on a rounded
  square, or `.bare` for the splash) and `TrueResLockup` (logo + name) are
  built on it. It replaces the placeholder `lib/widgets/app_icon.dart`.
- `tool/generate_app_icon_test.dart` uses the same painter, so the icons and
  the in-app logo can't drift. It writes the Android legacy and adaptive
  icons, the iOS AppIcon set, and the splash images (`drawable-*/splash_logo.png`
  and `LaunchImage.imageset`, 160 dp/pt). Re-run it with
  `flutter test tool/generate_app_icon_test.dart`, then strip the iOS icons'
  alpha (sips JPEG round-trip).
- iOS icon has light, dark and tinted versions (iOS 18+ switches with the
  home-screen appearance; earlier iOS uses the light one). Light: ink "True",
  deep-coral "Res" and ink pixel on off-white. Dark: the brand icon. Tinted:
  greyscale on black. `AppIcon.appiconset` is now a single-size set (three
  1024 px images plus `Contents.json`, written by the icon script); Xcode makes
  the smaller sizes, so the old per-size `Icon-App-*.png` files are gone.
  Android keeps one adaptive icon with a monochrome layer for themed icons.
- Native launch screens use the same near-black and logo: Android
  `launch_background.xml`, plus `values-v31` / `values-night-v31` for the
  Android 12+ splash API; iOS `LaunchScreen.storyboard`.
- `lib/screens/splash_screen.dart` continues the native splash with the logo
  in the same place. `_StartupGate` (`lib/app.dart`) shows it for at least
  900 ms, and while waiting on the server, then fades to the next screen
  (`AnimatedSwitcher`).
- Launcher names: `android:label` (app and share target) and iOS
  `CFBundleDisplayName` (app and Share Extension) are "TrueRes". The iOS
  photo-permission text and share-extension messages are renamed too.
- Tests: `test/widget_test.dart` checks the start screen comes first and
  waits it out. `flutter analyze` clean; 57 tests pass; Android debug APK and
  iOS simulator builds succeed.

## 2026-12-21 14:54 +0100 · Share to HD Status on iPhone
**Commit:** `dabfaf3`

**What changed**
- HD Status now appears in the iPhone share sheet for photos and videos (up to 30 at once). Sharing opens the app: one file opens like picking it on Home; several open the post flow together, the same as on Android. Sharing anything else shows "Only photos and videos can be sent to HD Status."

**How it works**
- New Share Extension target `ShareExtension` (bundle `com.example.hdStatus.ShareExtension`) in `ios/ShareExtension/`.
  - `ShareViewController` copies each shared file into the App Group `group.com.example.hdStatus`, under `incoming/`, lists them in `incoming/pending.json`, and opens the app at `hdstatus://share`.
  - Extensions can't call `UIApplication.open` directly, so it is called through the runtime on the UIApplication found in the responder chain. Extension-safe builds are required by Xcode.
- `IncomingSharePlugin.swift` serves the same channel as Android (`com.example.hd_status/incoming_share`). `takePending` handles a cold start. A `shared` call is sent when the app becomes active with new files. Taking the files moves them to `Caches/incoming/`, which the 24-hour temp cleanup already covers, and clears the list so each share arrives once.
- Dart: `IncomingShareService` now runs on iOS too. Home's share handling is unchanged.
- Project changes:
  - The `hdstatus` URL scheme and the `HDAppGroup` key in `Runner/Info.plist`.
  - App Group entitlements for both targets.
  - The extension is embedded before Flutter's script phases (avoids Xcode's build cycle error).
  - `ShareExtension.xcconfig` takes the version and build number from pubspec, so they always match the app.
- **Before a device build:** the App Group needs registering for the team (78GC9KLAUG). Xcode's automatic signing does this, or add it under Signing & Capabilities for both targets.
- Simulator and release (no-codesign) builds compile. Not yet tested in a simulator or on an iPhone.

**Files:** `ios/ShareExtension/*`, `ios/Runner/Media/IncomingSharePlugin.swift`, `ios/Runner/AppDelegate.swift`, `ios/Runner/Info.plist`, `ios/Runner/Runner.entitlements`, `ios/Runner.xcodeproj/project.pbxproj`, `lib/services/incoming_share_service.dart`

## 2026-12-21 14:54 +0100 · HD posting on iPhone (Swift port of the media code)
**Commit:** `dabfaf3`

**What changed**
- HD posting is switched back on for iPhone. Photos and videos are prepared on the phone and sent the same way as on Android. Build with `--dart-define=HD_IOS=false` to switch it off again (Home then says it's coming to iPhone soon).

**How it works**
- `ios/Runner/Media/` holds the Swift versions of the Android media code. They use the same channel names, methods and result maps, so the Dart code is shared:
  - `MediaProbe.swift` (`media_probe`): size, dimensions, rotation, duration, bitrate and an upright thumbnail, via AVFoundation/ImageIO. Also the trim screen's filmstrip frames.
  - `CloudImagePreparer.swift` (`cloud_media.prepareImage`): an upright JPEG that fits under the limit is copied with GPS removed. Otherwise it is re-encoded at quality 90/85/80, then scaled down from 4096 px in 15% steps (not below 1080 px). Transparent areas are flattened onto white.
  - `VideoEncoder.swift` (`video_encoder` + events): AVAssetReader/AVAssetWriter.
    - H.264 Main profile with no B-frames and AAC audio, in an MP4 with the index at the front (faststart).
    - Turned upright and scaled to the size Dart asks for, capped at 30 fps, trimmed for clips, at the requested average bitrate.
    - One job at a time. Progress events every 200 ms; a cancel sends no event, as on Android.
    - Unlike Android (which can only get High), it outputs the Main profile the Cloud API spec asks for.
  - `HdMediaPlugin.swift` registers the channels plus `storage.freeBytes`.
- `HdGate.supportedOnThisDevice` is now on for iOS unless `HD_IOS=false`.
- Fixed the iPhone home-screen and permission-prompt name: `CFBundleDisplayName` was "Hd Status" and is now "HD Status".
- Run in the iOS simulator (iPhone 17 Pro, iOS 26.0) on 2026-12-21:
  - Welcome and Home rendered, and the gallery loaded after allowing photo access.
  - Tapping a photo opened Post confirm. The Swift probe read it, and the Swift photo preparer produced a 4032×3024 JPEG of about 5.0 MB with no location data ("Ready to send").
  - Video encoding and the Share Extension were not exercised there. Encode output (size against the limit, orientation, audio, fps) is not yet checked on an iPhone.

**Files:** `ios/Runner/Media/MediaProbe.swift`, `ios/Runner/Media/CloudImagePreparer.swift`, `ios/Runner/Media/VideoEncoder.swift`, `ios/Runner/Media/HdMediaPlugin.swift`, `ios/Runner/AppDelegate.swift`, `ios/Runner.xcodeproj/project.pbxproj`, `lib/hd/hd_gate.dart`

## 2026-12-10 03:24 +0100 · HD hidden on iPhone; sharing into the app made reliable
**Commit:** `db95fe0`

**What changed**
- iPhone: HD posting is switched off until the iOS encoder is written. Home shows "HD posting is coming to iPhone soon." Picking, sharing in, or resuming a post shows the same message instead of failing partway.
- Sharing from the Gallery or another app now opens the HD Status that's already running, instead of starting a second copy inside the other app.
- A share that launches the app waits for it to connect, instead of saying "Still connecting" and dropping the file.
- A share that arrives while Welcome is showing is kept and opened once Home appears.
- A mix of photos and videos shared together (which Android labels `*/*`) is accepted. Anything that isn't a photo or video is left out.

**How it works**
- `HdGate.supportedOnThisDevice` is false on iOS, and `unavailableReason()` returns `iosUnavailableMessage` first, so every entry point (gallery pick, Browse files, multi-select, share, resume) is blocked.
- New `share/ShareReceiverActivity.kt` now carries the SEND / SEND_MULTIPLE intent filters. It's translucent, `noHistory` and excluded from recents. It forwards the intent to `MainActivity` with `NEW_TASK | CLEAR_TOP | SINGLE_TOP` and a ClipData of every URI plus `FLAG_GRANT_READ_URI_PERMISSION`, then finishes. `MainActivity` handles it in `onCreate` (cold start) or `onNewIntent` (warm), as before.
- `HdGate.settleBackend()` waits up to 20 seconds while the backend is still starting, or retries once if it started offline. It is used by `openMedia` and `_openShared`.
- `IncomingShareService` queues `shared` calls when nothing is listening yet. `takePending()` returns the launch share plus the queued ones, de-duplicated by path.
- `share_plus` wasn't added: it only shares *out* of an app. Receiving shares is this native intent handling.
- Tested in `test/incoming_share_test.dart`. The release APK builds. Not yet tested on a device (cold and warm share, mixed selection) or on an iPhone.

**Files:** `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/example/hd_status/share/ShareReceiverActivity.kt`, `lib/hd/hd_gate.dart`, `lib/services/incoming_share_service.dart`, `lib/screens/home_screen.dart`, `test/incoming_share_test.dart`

## 2026-12-10 03:24 +0100 · Restyled Settings, Paywall, FAQ, pages and forms; accessibility fixes
**Commit:** `db95fe0`

**What changed**
- Settings: large "Settings" title. The WhatsApp card shows the 24-hour window ring next to the number, with outlined Reconnect / Change number / Unlink buttons. The Plan card shows Pro/Free in the display font with a bar of today's remaining posts. The rows (codes, activity, help, legal, account) are grouped into rounded cards with icon tiles.
- Paywall: a PRO tag and a square close button replace the app bar. The headline uses the display font, benefits have round icons, and each plan tile has a radio-style check with an ink border when selected.
- FAQ, content pages, Recent HD posts, forms, Long video, Choose a clip, Result and Selected media now use a large-title header (square back button with the title under it) instead of the Material app bar. FAQ questions are separate cards; history rows are cards with a media-coloured icon.
- Accessibility: the form's star rating now reads "N of 5" and announces when selected. The share/save/edit buttons on Clips ready now have the 48 dp minimum touch target (they were 32 dp).

**How it works**
- New `HdTitleBar` (a `PreferredSizeWidget`) in `hd_widgets.dart` is used as `appBar:` on those screens.
- `_Group`/`_Tile` in `settings_screen.dart` replace the `ListTile` rows. `WindowRing` comes from `home_hero.dart`.
- Plan tiles are wrapped in `Semantics(selected:, button:)`.
- Not yet tested on a device. Large-text layouts were checked only by reading the code.

**Files:** `lib/screens/settings_screen.dart`, `lib/screens/paywall_screen.dart`, `lib/screens/content_screens.dart`, `lib/screens/form_screen.dart`, `lib/screens/clips_ready_screen.dart`, `lib/screens/long_video_screen.dart`, `lib/screens/manual_split_screen.dart`, `lib/screens/result_screen.dart`, `lib/screens/selected_media_screen.dart`, `lib/widgets/hd_widgets.dart`

## 2026-12-10 03:24 +0100 · Finish a post after the app was closed
**Commit:** `db95fe0`

**What changed**
- If the app is closed or killed in the middle of a post, Home shows a "Finish your HD post?" card next time, with Finish sending and Discard. Finishing reopens the post flow with only the items that weren't sent. It reuses the prepared file and the upload when they still exist, so it doesn't re-encode or re-upload.

**How it works**
- `PendingPostStore` (`lib/hd/pending_post.dart`) keeps the post in `SharedPreferences` under `pending_post`: each item's path, name, clip range, clip number and caption, the index of the next unsent item, and that item's prepared file and object key.
- `HdPostFlowController` saves it on `start()`, after preparing, after uploading, and after each send (which advances the index and drops the prepared file, so a sent item is never sent again). It clears it when the run ends and when the flow is closed (`dispose`). Only a kill leaves it behind.
- On Home, `load()` offers it only if something is left to send, it was saved less than 12 hours ago, and at least one file still exists. Finish re-probes the files and passes the saved work in as `HdPrefetch.restored(...)`, so the flow adopts it like Post confirm's background work.
- Tested by `test/pending_post_test.dart`. Not yet tested on a device by killing the app mid-post.

**Files:** `lib/hd/pending_post.dart`, `lib/hd/hd_post_flow_controller.dart`, `lib/hd/hd_prefetch.dart`, `lib/screens/home_screen.dart`, `lib/widgets/home/resume_post_card.dart`, `test/pending_post_test.dart`

## 2026-12-10 03:24 +0100 · Notification when a post lands in your chat
**Commit:** `db95fe0`

**What changed**
- If you leave the app while a post is sending, you get a notification when it's done: "Your HD video is in your chat" once WhatsApp confirms delivery, or "…is on the way" before that. If the post fails, the notification says it didn't go through and why. Nothing is shown while the app is open, and the notification is removed when you come back.

**How it works**
- `PostNotificationService` (`lib/services/post_notification_service.dart`) uses `flutter_local_notifications` on a new `post_status` channel with a fixed id (4202), so a later delivery confirmation replaces "on the way".
- It checks `WidgetsBinding.instance.lifecycleState` and only notifies when the app isn't resumed.
- Hooked into `HdPostFlowController`: the Ready transition, `_watchDelivery` (when the job is in the chat), `_fail`, and `onAppResumed` (clear).
- It relies on the notification permission already asked for after connecting. Not yet tested on a device.

**Files:** `lib/services/post_notification_service.dart`, `lib/hd/hd_post_flow_controller.dart`, `test/post_notification_test.dart`

## 2026-12-10 03:24 +0100 · Share to HD Status from other apps
**Commit:** `db95fe0`

**What changed**
- HD Status now appears in Android's share sheet for photos and videos. Sharing one file opens it like picking it on Home; sharing several opens the post flow with all of them. A post already in progress isn't interrupted.

**How it works**
- `AndroidManifest.xml` has `ACTION_SEND` / `ACTION_SEND_MULTIPLE` intent filters for `image/*` and `video/*`.
- `share/IncomingShare.kt` copies the shared content URIs into `cacheDir/incoming/` on a background thread (content URIs can lose permission once the activity changes).
- `MainActivity` hands them to Dart over `com.example.hd_status/incoming_share`: `takePending` for a cold start, and a `shared` call from `onNewIntent` while the app is running.
- `IncomingShareService` (`lib/services/incoming_share_service.dart`) exposes these as a stream. Home opens them (`_openShared`).
- `TempStorageService` cleans `incoming/` along with `share/`.
- Parsing is tested by `test/incoming_share_test.dart`. The release build compiles. Not yet tested on a device.

**Files:** `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/example/hd_status/MainActivity.kt`, `android/app/src/main/kotlin/com/example/hd_status/share/IncomingShare.kt`, `lib/services/incoming_share_service.dart`, `lib/services/temp_storage_service.dart`, `lib/screens/home_screen.dart`, `test/incoming_share_test.dart`

## 2026-12-10 03:05 +0100 · Preparing progress no longer restarts
**Commit:** `bb84b17` (branch `redesign`)

**What changed**
- The "Getting it ready" percentage (Post confirm and the Prepare step)
  used to run 0→100% again for every encode pass. Now it climbs once.
- If a video needs another pass because it came out over WhatsApp's size
  limit, the line says "Making it smaller to fit WhatsApp…".

**How it works**
- `HdMediaPreparer._prepareVideo` re-encodes up to 4 times when the output
  is over the target size (Android's VBR quality floor can ignore the
  requested bitrate). Each pass now fills its own share of one bar (ending
  at 60%, 85%, 95% and 99%) instead of reporting 0–100% by itself.
- "Checking" (100%) is reported only once the file fits.
- `HdMediaPreparer.shrinking` (true from the second pass on) is passed up
  through `HdPrefetch.shrinking` and `HdPostFlowController.shrinking` to the
  status text.

**Notes**
- Analyzer clean, 50 tests pass. Not yet tested on a device.

**Files:** `lib/hd/hd_media.dart`, `lib/hd/hd_prefetch.dart`,
`lib/hd/hd_post_flow_controller.dart`,
`lib/widgets/hd_post_flow/preparing_step_view.dart`,
`lib/widgets/hd_post_flow/hd_post_flow_body.dart`,
`lib/screens/post_confirm_screen.dart`

---

## 2026-12-10 03:05 +0100 · 3.0 redesign: new look, layout and app icon
**Commit:** `bb84b17` (branch `redesign`)

**What changed**
- **Colours:** quiet neutrals (off-white `#F5F5F3` / charcoal `#121214`)
  with one coral accent (`#BF4019` light, `#F07050` dark), used only for the
  main button, progress and the connection ring. Green only means
  done/delivered.
- **Fonts:** Bricolage Grotesque for headings, Manrope for everything else
  (replaces DM Sans). File facts use tabular figures instead of monospace.
- **Home:**
  - a greeting with "What are we posting today?";
  - a ring showing how much of the 24-hour WhatsApp window is left (when
    connected);
  - an All / Videos / Photos switch;
  - a Recent strip;
  - a staggered 3-column grid with rounded tiles.
- **Post confirm:** the media fills the screen, with caption, background
  upload status and **Send in HD** (was "Post in HD") in a bottom panel.
- **Post flow:** Preparing and Sending are now one timeline (Prepare →
  Upload → Send → In your chat → Forward to Status) whose steps light up in
  turn.
- **Ready:** a three-card swipe guide for forwarding to Status, with an
  "In your chat" / "On its way" pill.
- **Welcome:** the photo collages are replaced by drawn graphics (a chat
  bubble, and a video cut into clips).
- **App icon:** a coral Status-style ring around "HD" on near-black,
  adaptive on Android 8+.
- All posting behaviour is unchanged.

**How it works**
- **Theme:** `AppColors` holds the new palette, checked for WCAG AA
  contrast (≥ 4.5:1 for body text on its background). New roles
  (`faintText`, `media`, `success`, `successSoft`, `ink`, `onInk`) are in
  `AppPaletteExtension`. `AppFonts` and `AppRadius` hold the families and
  corner radii.
- **Fonts:** static TTFs downloaded from Google Fonts and bundled in
  `assets/fonts`. Their SIL OFL licences are in `assets/licenses` and are
  registered with Flutter's licence page in `main.dart`.
- **Timeline:** `HdTimeline` (`hd_widgets.dart`) draws the stages.
  `HdPostTimelineView` (`hd_post_flow/post_timeline_view.dart`) is shared by
  `PreparingStepView` and `SendingStepView`, so the controller's phases are
  untouched.
- **Grid:** `SliverMasonryGrid` from `flutter_staggered_grid_view`. Each
  tile keeps its media's proportions (clamped 0.6–1.33), and thumbnails are
  requested at that aspect.
- **Icon:** `tool/generate_app_icon_test.dart` draws it with the bundled
  font and writes every Android/iOS size. Run it with
  `flutter test tool/generate_app_icon_test.dart`. iOS copies are flattened
  to RGB because the App Store rejects alpha.

**Notes**
- Verified with `flutter analyze`, the 50 tests, and Android/iOS release
  builds. Not yet tested on a device.
- The design preview's accent was `#C8461F`. The app uses `#BF4019` so
  coral text on the light background also passes 4.5:1.

**Files:** `lib/theme/app_theme.dart`, `lib/main.dart`,
`lib/widgets/hd_widgets.dart`, `lib/widgets/primary_button.dart`,
`lib/widgets/home/*`, `lib/widgets/hd_post_flow/*`,
`lib/screens/home_screen.dart`, `lib/screens/post_confirm_screen.dart`,
`lib/screens/welcome_screen.dart`, `pubspec.yaml`, `assets/fonts`,
`assets/licenses`, `tool/generate_app_icon_test.dart`, Android
`res/mipmap-*` and `values/colors.xml`, iOS `AppIcon.appiconset`

---

## 2026-12-05 05:39 +0100 · Seamless posting
**Commit:** `9ecf5ac`

**What changed**
- **Background prepare and upload:** Post confirm prepares (and, when
  connected, uploads) the post while the user watches the preview or types a
  caption. "Post in HD" then mostly just sends.
- **Ad preloading:** "Watch an ad" plays at once.
- **Reconnect reminder:** a notification 2 hours before the 24-hour WhatsApp
  window closes.
- **Delivery-aware Ready screen:** it says "On its way to WhatsApp" until
  delivery is confirmed, then switches to "Ready in WhatsApp".

**How it works**
- **Background work:** `HdPrefetch` runs the same preparation as the post
  flow and uploads via `/v1/media/upload-url`. `HdPostFlowController`
  adopts its result (`_adoptPrefetch`) instead of starting over. Uploads
  don't use up a post; only `/v1/send` does.
- **Ads:** `RewardedAdService.preload()` keeps one ad for up to 55 minutes;
  `show()` uses it when it's fresh. Never for Pro accounts, and never if
  consent doesn't allow ads.
- **Reminder:** `ConnectionReminderService` reschedules one local
  notification (`windowExpiresAt − 2 h`) on every session refresh, and
  cancels it on unlink or account deletion. It asks for notification
  permission once, after the first WhatsApp connection.
- **Ready screen:** `_track()` marks delivery confirmed; otherwise
  `_watchDelivery()` keeps checking for up to 5 minutes.
- Full details: [SEAMLESS_POSTING.md](SEAMLESS_POSTING.md).

**Notes**
- `flutter_local_notifications` is pinned to `^22.3.3`; 23.x needs Android
  API 37.
- Verified with analyze, tests and Android/iOS release builds. Not yet
  tested on a device.

**Files:** `lib/hd/hd_prefetch.dart`,
`lib/services/connection_reminder_service.dart`,
`lib/services/rewarded_ad_service.dart`, `lib/services/backend.dart`,
`lib/hd/hd_post_flow_controller.dart`, `lib/screens/post_confirm_screen.dart`,
`lib/screens/hd_post_flow_screen.dart`, `lib/screens/connect_screen.dart`,
`lib/widgets/hd_post_flow/ready_step_view.dart`,
`lib/widgets/hd_post_flow/hd_post_flow_body.dart`,
`android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml`

---

## 2026-12-05 05:09 +0100 · Simpler connect, new AdMob account, no ads for Pro
**Commit:** `f463377`

**What changed**
- **Connect/reconnect screens:** reduced to a title, one line, a tappable
  message preview and an "Open WhatsApp and send" button.
- **Post confirm:** the "Sending to" and allowance cards are removed.
- **Pro users** are never shown an ad.
- **Bug-report form:** empty optional fields no longer cause "expected
  string, received null".
- **New AdMob account** (`ca-app-pub-2558168101779854`) and backend URL
  `https://hdstatus-api.deployden.dev`.

**How it works**
- **Dev connect:** dev builds open WhatsApp with the message typed, so
  Meta's 24-hour window really opens. When the user returns, the app calls
  `/dev/inbound`, standing in for the webhook the dev backend doesn't get.
- **No ads for Pro:**
  - Ad decisions use a fresh quota (`HdGate.freshQuota`), never the cached
    one, which can predate an upgrade.
  - After an `AD_REQUIRED` send error, the app retries the send if the quota
    says the user can post.
  - A Pro account is never shown an ad (`HdGate.isProAccount`).
- **Forms:** `compactAnswers()` drops unanswered optional fields.
- **Refactor:** the post flow is split into `HdPostFlowController` plus
  per-step views in `lib/widgets/hd_post_flow/`.

---

## 2026-11-04 14:37 +0100 · Server-side video encode, AdMob/RevenueCat, HD-only flow
**Commit:** `22d7b34`

**What changed**
- **Video uploads:** whole videos ≤ ~31 MB and ≤ 90 s upload unchanged
  (the server makes the final file). Other videos get one light encode.
- **New "processing" status:** "Preparing your HD video…" while the server
  encodes.
- **AdMob:** real App IDs, Google consent (UMP), and a "Confirming your
  reward" state.
- **RevenueCat:** identity confirmed before purchase or restore; renewal
  disclosure, trial line, privacy and terms links on the paywall.
- **HD only:** "Share without HD" removed.
- **Post confirm:** video preview player.
- **Long video:** "Choose a clip manually" sends the trimmed range as one HD
  post.
- **Linked number** shown with a Change option; only photos and videos
  accepted.
- **Fixes:** the Ready-screen RangeError, null form answers, and a setState
  error when opening Settings offline.

**How it works**
- **Pass-through rule:** `canUploadUnchanged()`, active only when the server
  sends `targetBytes`.
- **Light encode:** capped at the source bitrate and 20 Mbps, 30 fps via
  `FrameDropEffect`, and constant bitrate where the encoder supports it
  (Android's VBR quality floor ignores lower bitrates).
- **Processing:** polled for up to 5 minutes.
- **Logging:** console logs redact install tokens and signed URLs.
- **iOS build:** needed google_mobile_ads 9.2.0, and `device_info_plus`
  was dropped.

---

## 2026-10-14 15:03 +0100 · Release-only crash fixes, dev connect, gallery sort/filter
**Commit:** `1cb198c`

**What changed**
- Fixed two crashes that only happened in release builds.
- Connecting works on the dev backend via `/dev/inbound`.
- Home gallery: Sort, Filter (video length, album) and Browse files.

**How it works**
- **Encoder crash:** Media3 is pinned to the version `video_player` brings
  in at runtime (1.9.2). Compiling against 1.4.1 crashed the first HD
  encode on a removed class.
- **Launch crash:** R8 keep rules for Room's generated `WorkDatabase_Impl`
  constructor, which stripping removed.
- **Test-key guard:** a RevenueCat `test_` key is ignored in release builds,
  because the SDK closes the app if one is used there.
- **Sort and filter:** applied by the phone's media store, so paging stays
  correct.

---

## 2026-10-13 00:51 +0100 · HD posts through the WhatsApp Cloud API bot relay
**Commit:** `1f60db3`

**What changed**
- HD posts are delivered to the user's own WhatsApp chat by the HD Status
  bot number, then forwarded to Status.
- New 2.0 screens: gallery Home, Post confirm, Preparing, Connect, Sending,
  Ready, Long video, Settings, FAQ, forms and paywall.
- The "Share without HD" path no longer upscales: it passes files through
  when WhatsApp accepts them, and otherwise re-encodes at native resolution.
  The Preparing screen design is shared by both paths.

**How it works**
- **API:** client in `lib/api/` (install, config, session, link, quota,
  presigned upload, send, content, forms).
- **Session state:** `HdBackend` holds the install token (secure storage),
  config, session and quota.
- **Media prep:** to Cloud API limits (H.264/AAC faststart MP4, JPEG ≤ 5 MB).
- **Monetization:** AdMob rewarded ads with server-side verification, and
  RevenueCat subscriptions. Pro comes from the server session.

---

## 2026-09-24 22:05 +0100 · DM Sans Medium/SemiBold
**Commit:** `0e3e390`

Adds the 500 and 600 weights, so every weight the theme uses renders from its
own font file.

## 2026-09-24 21:59 +0100 · Bundle DM Sans locally
**Commit:** `d22627e`

The font is bundled in `assets/fonts` instead of being downloaded by
`google_fonts` on first use.

## 2026-09-23 15:04 +0100 · Video target from display orientation
**Commit:** `ccc5228`

The encode target is planned from the video's display orientation (it reads
the rotation tag), so portrait clips stored landscape aren't encoded
sideways.

## 2026-09-22 23:49 +0100 · Stop downscaling media
**Commit:** `78b268a`

Sources at or above the quality floor pass through or are re-encoded at their
native resolution; smaller ones were upscaled. *(The upscaling was later
removed in `1f60db3`, 2026-10-13.)*

## 2026-09-22 23:39 +0100 · Filmstrip trim UI
**Commit:** `3fbde32`

The manual split trim control got real frames (`FilmstripExtractor.kt`), a
time ruler and a decorative waveform.

## 2026-09-22 23:19 +0100 · Automatic or manual clip splitting
**Commit:** `dd87ee0`

Long videos can be split automatically or by choosing one clip range
manually.

## 2026-09-17 17:52 +0100 · App internet access
**Commit:** `2a5397f`

Added internet access to the app (no further details recorded).

## 2026-09-16 03:25 +0100 · Picker loading dialog timing
**Commit:** `5a26afb`

The "checking file" dialog appears only if picking is still unresolved after
500 ms.

## 2026-09-16 03:06 +0100 · Image resize target, file-size caps
**Commit:** `8e78aa5`

- Image long edge raised to 2200 px.
- File-size caps: 2 GB for free users, 4 GB for everyone.
- Fixed the missing feedback while large or cloud files load.

## 2026-09-16 01:58 +0100 · Large-file picking fix, thumbnails
**Commit:** `c1554a4`

Fixed picking large files; added thumbnails to the long video and clips
screens.

## 2026-09-16 01:01 +0100 · Image pipeline fixes, screen redesign
**Commit:** `42a0f00`

- Better image resize and JPEG quality.
- Image processing moved off the UI thread.
- Redesigned core screens.

## 2026-09-15 23:54 +0100 · Initial MVP
**Commit:** `e7eb591`

On-device optimization and long-video splitting, native Kotlin
share/probe/encode channels, and a local quota.
