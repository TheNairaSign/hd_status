import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../api/api_models.dart';
import '../models/media_info.dart';
import '../screens/long_video_hd_screen.dart';
import '../screens/paywall_screen.dart';
import '../screens/post_confirm_screen.dart';
import '../screens/selected_media_screen.dart';
import '../services/backend.dart';
import '../services/rewarded_ad_service.dart';
import 'hd_media.dart';

enum AdUnlock { unlocked, cancelled, failed }

/// Shared quota/ads/paywall steps used by Post confirm and the post flow.
class HdGate {
  const HdGate._();

  /// Spec §5: show a rewarded ad with SSV userId, then poll GET /v1/quota
  /// (1 s, up to 10 s) until the server reports `ad_ready`. The app never
  /// credits itself; in debug builds with dev routes it asks the backend
  /// to simulate the SSV callback, since test ads never send one.
  static Future<AdUnlock> unlockWithAd() async {
    final backend = HdBackend.instance;
    final userId = backend.session.user?.id;
    if (userId == null) return AdUnlock.failed;

    final outcome = await RewardedAdService.instance.show(userId: userId);
    if (outcome == AdOutcome.dismissed) return AdUnlock.cancelled;
    if (outcome == AdOutcome.failed) return AdUnlock.failed;

    if (ApiConfig.devRoutes) {
      try {
        await backend.api.devAdReward();
      } on ApiException {
        // Fall through to polling — a real SSV callback may still arrive.
      }
    }
    for (var i = 0; i < 10; i++) {
      try {
        final q = await backend.refreshQuota();
        if (q.next == QuotaNext.adReady || q.next == QuotaNext.allowance || q.next == QuotaNext.bonus) {
          return AdUnlock.unlocked;
        }
      } on ApiException {
        // Keep polling.
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return AdUnlock.failed;
  }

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

  /// Routes a picked file: HD path (Post confirm, or Long video when it's
  /// longer than one Status clip) when the server is usable, otherwise the
  /// on-device path (Selected media), which also handles its own errors.
  static Future<void> openMedia(BuildContext context, {required String path, required String name}) async {
    final backend = HdBackend.instance;
    if (!backend.hdAvailable) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SelectedMediaScreen(filePath: path, fileName: name)),
      );
      return;
    }

    final MediaInfo info;
    try {
      info = await probeForHd(path, name);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("We can't read this file. Try a different one.")),
      );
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
        builder: (_) => info.needsSplitting
            ? LongVideoHdScreen(info: info)
            : PostConfirmScreen(source: HdPostSource(info: info)),
      ),
    );
  }

  /// The on-device fallback ("Share without HD") for a file.
  static Future<void> shareWithoutHd(BuildContext context, MediaInfo info) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SelectedMediaScreen(filePath: info.filePath, fileName: info.fileName)),
    );
  }
}
