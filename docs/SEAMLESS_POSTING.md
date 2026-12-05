# Seamless posting: how it works

Four changes made on 2026-12-05 to cut the waiting and the surprises in an HD
post. Each section covers what the user sees, how it works, the files
involved, and the edge cases.

---

## 1. Background prepare and upload

**What the user sees.** As soon as Post confirm opens, a small line appears
under the media details: "Getting it ready in the background… 42%", then
"Uploading in the background… 80%", then "Uploaded · ready to send". When they
tap **Post in HD**, the post usually goes straight to sending.

**How it works.**

1. `PostConfirmScreen.initState` creates an `HdPrefetch` for the selected
   source and calls `start()`.
2. `HdPrefetch.start()` runs the same `HdMediaPreparer.prepare()` the post
   flow uses. That's a pass-through for videos the server will encode, a light
   encode for clips, or JPEG preparation for photos. If WhatsApp is already
   connected (`HdBackend.linked`), it also asks for an upload URL
   (`POST /v1/media/upload-url`) and uploads the file. It keeps the result as
   `prepared` (the file) and `objectKey` (where the server stored it).
3. Tapping **Post in HD** passes the prefetch to `HdPostFlowScreen`, which
   passes it to `HdPostFlowController`.
4. For the first item, `HdPostFlowController._adoptPrefetch()` takes it over:
   - If the prefetch is still running, the flow waits for it and mirrors its
     progress: preparing → Preparing screen, uploading → Sending screen.
   - Then it calls `handOff()` and keeps whatever the prefetch got
     (`_prepared`, `_objectKey`).
   - Anything still missing is done the normal way afterwards. If WhatsApp
     wasn't connected, the flow connects and then uploads. If preparing
     failed, the flow prepares again and shows the error.
5. The flow then connects (if needed), checks the quota and sends. An
   uploaded post skips the upload step entirely.

**Why it's safe.** An upload doesn't use up an HD post; only `POST /v1/send`
does. An upload that's never sent expires on the server.

**Cleanup.**
- If the user leaves Post confirm without posting, `HdPrefetch.cancel()`
  stops the encode, aborts the upload and deletes the prepared temp file.
- The user's original file is never deleted (a pass-through "prepared" file
  *is* the original).
- After `handOff()`, `cancel()` does nothing; the flow owns the file.
- If the user cancels the flow while it's waiting on the prefetch, the flow
  cancels the prefetch too, and stops instead of preparing again.

**Edge cases.**
- Only one video encode can run at a time (native `VideoEncoder`). The flow
  never starts a second encode for the first item; it waits for the
  prefetch's.
- If the user changes WhatsApp number between upload and send, the send may
  fail with `MEDIA_NOT_FOUND`. The existing retry path then re-uploads.
- The caption isn't part of the upload, so editing it doesn't affect the
  background work.

**Files.** `lib/hd/hd_prefetch.dart`, `lib/screens/post_confirm_screen.dart`,
`lib/screens/hd_post_flow_screen.dart`,
`lib/hd/hd_post_flow_controller.dart` (`_adoptPrefetch`).

---

## 2. Ad preloading

**What the user sees.** "Watch an ad" plays at once instead of after a load
of up to 20 seconds.

**How it works.**

1. `RewardedAdService.preload()` loads one rewarded ad in the background
   and keeps it, with the time it was loaded.
2. It's called:
   - on Post confirm, once a fresh quota says `next: watch_ad` and the
     account isn't Pro;
   - in the post flow, when the quota check reaches the "Unlock" step.
3. `RewardedAdService.show()` uses the preloaded ad if it's fresh (waiting
   for it if it's still loading), and only loads a new one otherwise. The
   server-side verification identity (`ServerSideVerificationOptions(userId)`)
   is still set at show time, with the linked user then.

**Rules.**
- At most one preloaded ad.
- It's discarded after 55 minutes; Google expires loaded ads after an hour.
- No preload while an ad is showing.
- No preload unless consent already allows ads. `preload()` never opens the
  consent form; `show()` does that if needed.
- Pro accounts never trigger a preload (`HdGate.isProAccount`).

**Files.** `lib/services/rewarded_ad_service.dart`,
`lib/screens/post_confirm_screen.dart`, `lib/hd/hd_post_flow_controller.dart`.

---

## 3. Reconnect reminder

**What the user sees.** A notification 2 hours before their WhatsApp
connection pauses: "HD posting pauses in 2 hours. Tap to send us a quick
message and keep posting in HD." Tapping it opens the app, where Home shows
the Reconnect banner.

**Background.** WhatsApp only lets the bot message a user for 24 hours after
that user's last message. When that window closes, posting needs a reconnect.
The reminder moves that step out of the middle of a post.

**How it works.**

1. `ConnectionReminderService.sync(session)` runs after every session load
   (`HdBackend._loadSession`) and after unlinking or deleting the account.
2. If the session is linked and its window is open, it schedules one local
   notification (fixed id `4201`, replacing any previous one) for
   `windowExpiresAt - 2 hours`. Otherwise it cancels the reminder.
3. The time is scheduled as an absolute UTC instant
   (`tz.TZDateTime.from(…, tz.UTC)`), so the device's time-zone name isn't
   needed.
4. On Android it uses `inexactAllowWhileIdle`: no exact-alarm permission is
   needed, and a few minutes' drift is fine for a reminder.
5. `askPermissionOnce()` requests notification permission the first time
   WhatsApp gets connected, in the post flow's Connected step or on the
   standalone Connect screen. It asks only once ever (flag
   `reminder_permission_asked`).

**Platform setup.**
- Android:
  - `RECEIVE_BOOT_COMPLETED`, plus the plugin's
    `ScheduledNotificationReceiver` and `ScheduledNotificationBootReceiver`
    in `AndroidManifest.xml`, so reminders survive a reboot or update.
  - Core library desugaring in `android/app/build.gradle.kts`.
- `flutter_local_notifications` is pinned to `^22.3.3`. Version 23 needs
  Android API 37, and the Android Gradle Plugin recommends API 36 at most.

**Files.** `lib/services/connection_reminder_service.dart`,
`lib/services/backend.dart`, `lib/hd/hd_post_flow_controller.dart`,
`lib/screens/connect_screen.dart`, `android/app/build.gradle.kts`,
`android/app/src/main/AndroidManifest.xml`.

---

## 4. Delivery-aware Ready screen

**What the user sees.**
- If WhatsApp has confirmed delivery: "Ready in WhatsApp. Your HD video is
  in your chat…".
- If not yet: "On its way to WhatsApp. Your HD video is on the way to your
  chat… It usually arrives within a minute." The screen switches to
  "Ready in WhatsApp" once delivery is confirmed.

**How it works.**

1. `_track()` polls `GET /v1/send/{id}`: every 3 s, for up to 5 minutes while
   the server is `processing`, then up to 60 s for delivery. If the job
   reaches `delivered` or `read`, `_deliveryConfirmed` is set.
2. If it hasn't, the job id is kept. Once the Ready screen appears,
   `_watchDelivery()` keeps checking every 5 s for up to 5 more minutes and
   flips `_deliveryConfirmed` when the job is in the chat.
3. `ReadyStepView` takes `deliveryConfirmed` and picks the title and body
   from it.

**Note.** The dev backend doesn't receive Meta's webhook, so delivery is
never confirmed there and the screen stays on "On its way".

**Files.** `lib/hd/hd_post_flow_controller.dart` (`_track`,
`_watchDelivery`), `lib/widgets/hd_post_flow/ready_step_view.dart`,
`lib/widgets/hd_post_flow/hd_post_flow_body.dart`.

---

## Not done yet

- **Push notifications when a post is delivered:** needs a push service and
  the backend sending a push on delivery.
- **Resuming a post after the app is killed:** retries already reuse the
  prepared file and the upload. Resuming after a restart would need the
  post's progress saved to the phone.
