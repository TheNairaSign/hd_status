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

## 2026-12-07 18:06 +0100 · Preparing progress no longer restarts
**Commit:** uncommitted (branch `redesign`)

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

## 2026-12-07 16:19 +0100 · 3.0 redesign: new look, layout and app icon
**Commit:** uncommitted (branch `redesign`)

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
**Commit:** `6c2fe6d`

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
**Commit:** `70c68d4`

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
**Commit:** `2e49b08`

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
**Commit:** `02f259a`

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
**Commit:** `3226151`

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
**Commit:** `be2e86e`

Adds the 500 and 600 weights, so every weight the theme uses renders from its
own font file.

## 2026-09-24 21:59 +0100 · Bundle DM Sans locally
**Commit:** `9ddd132`

The font is bundled in `assets/fonts` instead of being downloaded by
`google_fonts` on first use.

## 2026-09-23 15:04 +0100 · Video target from display orientation
**Commit:** `e192e97`

The encode target is planned from the video's display orientation (it reads
the rotation tag), so portrait clips stored landscape aren't encoded
sideways.

## 2026-09-22 23:49 +0100 · Stop downscaling media
**Commit:** `52828d2`

Sources at or above the quality floor pass through or are re-encoded at their
native resolution; smaller ones were upscaled. *(The upscaling was later
removed in `3226151`, 2026-10-13.)*

## 2026-09-22 23:39 +0100 · Filmstrip trim UI
**Commit:** `fb3f1ae`

The manual split trim control got real frames (`FilmstripExtractor.kt`), a
time ruler and a decorative waveform.

## 2026-09-22 23:19 +0100 · Automatic or manual clip splitting
**Commit:** `e560547`

Long videos can be split automatically or by choosing one clip range
manually.

## 2026-09-17 17:52 +0100 · App internet access
**Commit:** `67d2dd7`

Added internet access to the app (no further details recorded).

## 2026-09-16 03:25 +0100 · Picker loading dialog timing
**Commit:** `168a323`

The "checking file" dialog appears only if picking is still unresolved after
500 ms.

## 2026-09-16 03:06 +0100 · Image resize target, file-size caps
**Commit:** `7fbdf52`

- Image long edge raised to 2200 px.
- File-size caps: 2 GB for free users, 4 GB for everyone.
- Fixed the missing feedback while large or cloud files load.

## 2026-09-16 01:58 +0100 · Large-file picking fix, thumbnails
**Commit:** `18c7883`

Fixed picking large files; added thumbnails to the long video and clips
screens.

## 2026-09-16 01:01 +0100 · Image pipeline fixes, screen redesign
**Commit:** `b4d393f`

- Better image resize and JPEG quality.
- Image processing moved off the UI thread.
- Redesigned core screens.

## 2026-09-15 23:54 +0100 · Initial MVP
**Commit:** `e4f505f`

On-device optimization and long-video splitting, native Kotlin
share/probe/encode channels, and a local quota.
