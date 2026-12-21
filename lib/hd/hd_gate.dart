import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../api/api_client.dart';
import '../api/api_config.dart';
import '../api/api_models.dart';
import '../models/media_info.dart';
import '../screens/long_video_hd_screen.dart';
import '../screens/paywall_screen.dart';
import '../screens/post_confirm_screen.dart';
import '../services/backend.dart';
import '../services/rewarded_ad_service.dart';
import 'hd_media.dart';
import 'media_types.dart';

enum AdUnlock {
  /// The server credited the reward; the post can go ahead.
  unlocked,

  /// The ad was watched to the end, but the server hasn't confirmed the
  /// reward yet (AdMob's SSV callback can lag). Recheck later; never show
  /// another ad for it.
  pending,

  /// Closed before the reward was earned.
  cancelled,

  /// Couldn't load or show an ad.
  failed,

  /// Ads can't be requested under the user's consent choice.
  notAllowed,
}

/// Shared quota/ads/paywall steps used by Post confirm and the post flow.
class HdGate {
  const HdGate._();

  /// Spec §5: show a rewarded ad with SSV userId set to the currently
  /// linked user, then poll GET /v1/quota (1 s, up to 10 s) until the
  /// server reports the reward. The app never credits itself: an earned
  /// reward the server hasn't confirmed yet is [AdUnlock.pending], and the
  /// caller rechecks with [recheckReward] instead of showing another ad.
  ///
  /// With dev routes on, it also asks the backend to simulate the SSV
  /// callback (POST /dev/ad-reward), since test ads never send one.
  static Future<AdUnlock> unlockWithAd() async {
    final backend = HdBackend.instance;
    final userId = backend.session.user?.id;
    if (userId == null) return AdUnlock.failed;

    final outcome = await RewardedAdService.instance.show(userId: userId);
    switch (outcome) {
      case AdOutcome.dismissed:
        return AdUnlock.cancelled;
      case AdOutcome.failed:
      case AdOutcome.busy:
        return AdUnlock.failed;
      case AdOutcome.notAllowed:
        return AdUnlock.notAllowed;
      case AdOutcome.rewarded:
        break;
    }

    if (ApiConfig.devRoutes) {
      try {
        await backend.api.devAdReward();
      } on ApiException {
        // Fall through to polling — a real SSV callback may still arrive.
      }
    }
    for (var i = 0; i < 10; i++) {
      if (await _rewardCredited()) return AdUnlock.unlocked;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return AdUnlock.pending;
  }

  /// True for a Pro account by either source: the quota's plan or the
  /// session's Pro flag. Pro accounts are never shown an ad.
  static bool isProAccount(Quota quota) => quota.isPro || HdBackend.instance.isPro;

  /// The quota to decide a post on, always fetched fresh (a cached one can
  /// predate an upgrade or a promoter/admin grant). If it says "watch an ad"
  /// for a Pro account, the session and quota are refreshed once more in
  /// case one of them lagged. Throws [ApiException] when the server can't
  /// be reached.
  static Future<Quota> freshQuota() async {
    final backend = HdBackend.instance;
    var quota = await backend.refreshQuota();
    if (quota.next == QuotaNext.watchAd && isProAccount(quota)) {
      await backend.refreshSession();
      quota = await backend.refreshQuota();
    }
    return quota;
  }

  /// Shown instead of an ad when the server asks a Pro account for one.
  static const proAdMessage = "Your Pro posts are still updating, so we didn't show you an ad. Try again in a moment.";

  /// One quota check for a reward that was earned but not yet confirmed.
  static Future<AdUnlock> recheckReward() async => await _rewardCredited() ? AdUnlock.unlocked : AdUnlock.pending;

  static Future<bool> _rewardCredited() async {
    try {
      final q = await HdBackend.instance.refreshQuota();
      return q.next == QuotaNext.adReady || q.next == QuotaNext.allowance || q.next == QuotaNext.bonus;
    } on ApiException {
      return false;
    }
  }

  /// User-facing text for an ad attempt that didn't unlock anything.
  static String adProblemMessage(AdUnlock result) => switch (result) {
    AdUnlock.notAllowed => 'Ads are off under your privacy choices. Change them in Settings, or go Pro.',
    AdUnlock.cancelled => 'The ad was closed before the end, so nothing was unlocked.',
    _ => "We couldn't load an ad right now. Try again in a moment.",
  };

  /// Opens the paywall and reports whether the user is Pro afterwards.
  static Future<bool> paywall(BuildContext context, {String heading = 'More HD posts with Pro'}) async {
    await PaywallScreen.show(context, heading: heading);
    try {
      await HdBackend.instance.refreshSession();
      if (HdBackend.instance.linked) await HdBackend.instance.refreshQuota();
    } on ApiException {
      // Use whatever state we have.
    }
    return HdBackend.instance.isPro;
  }

  static Future<bool> openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Routes a picked file to Post confirm, or to Long video when it's longer
  /// than one Status clip. HD is the only path: when the server can't take
  /// posts right now, this says why instead of opening anything.
  static Future<void> openMedia(BuildContext context, {required String path, required String name}) async {
    // Every picked file comes through here (gallery, Browse files, the
    // offline path), so this one check covers them all.
    if (!isPhotoOrVideo(path) && !isPhotoOrVideo(name)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(kOnlyPhotosAndVideos)));
      return;
    }
    await settleBackend();
    if (!context.mounted) return;
    final unavailable = unavailableReason();
    if (unavailable != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(unavailable)));
      return;
    }

    final MediaInfo info;
    try {
      info = await probeForHd(path, name);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("We can't read this file. Try a different one.")));
      return;
    }
    if (!context.mounted) return;

    if (info.exceedsMaxSourceDuration) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This video is longer than 30 minutes. Please choose a shorter clip.')),
      );
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            info.needsSplitting ? LongVideoHdScreen(info: info) : PostConfirmScreen(source: HdPostSource(info: info)),
      ),
    );
  }

  /// iPhone uses the Swift port of the native media code (ios/Runner/Media).
  /// Build with `--dart-define=HD_IOS=false` to switch HD off there again
  /// (Home then says it's coming soon).
  static const _iosHdEnabled = bool.fromEnvironment('HD_IOS', defaultValue: true);

  static bool get supportedOnThisDevice => !Platform.isIOS || _iosHdEnabled;

  static const iosUnavailableMessage = 'HD posting is coming to iPhone soon.';

  /// Waits for the backend before a check: retries once if the app started
  /// offline, and waits out a start still in progress (e.g. the app was
  /// just launched by a share) instead of failing with "Still connecting".
  static Future<void> settleBackend({Duration timeout = const Duration(seconds: 20)}) async {
    final backend = HdBackend.instance;
    if (backend.status == BackendStatus.offline) await backend.start();
    if (backend.status != BackendStatus.starting) return;
    final settled = Completer<void>();
    void check() {
      if (backend.status != BackendStatus.starting && !settled.isCompleted) settled.complete();
    }

    backend.addListener(check);
    try {
      await settled.future.timeout(timeout, onTimeout: () {});
    } finally {
      backend.removeListener(check);
    }
  }

  /// Why HD posting can't start right now, or null when it can.
  static String? unavailableReason() {
    if (!supportedOnThisDevice) return iosUnavailableMessage;
    final backend = HdBackend.instance;
    final config = backend.config;
    if (backend.status == BackendStatus.starting) return 'Still connecting to $kAppName. Try again in a moment.';
    if (backend.status == BackendStatus.offline || config == null) {
      return "Can't reach $kAppName. Check your connection and try again.";
    }
    if (config.maintenanceMode) return "HD posting is paused for maintenance. We'll be back soon.";
    if (!backend.hdAvailable) return "HD posting isn't available in your region yet.";
    return null;
  }
}
