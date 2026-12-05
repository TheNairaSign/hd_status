import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../api/api_config.dart';
import 'ad_consent_service.dart';

enum AdOutcome {
  /// AdMob reported the reward earned and the ad was closed. The server
  /// still has to confirm it via SSV before a post unlocks.
  rewarded,

  /// Closed before the reward was earned.
  dismissed,

  /// Couldn't load or show (no fill, network, SDK error).
  failed,

  /// Consent rules don't allow ads to be requested right now.
  notAllowed,

  /// Another ad is already loading or showing.
  busy,
}

/// Rewarded ads with AdMob server-side verification (spec §5). The app
/// never grants itself a reward: it only shows the ad with SSV userId set,
/// and the backend credits the post when AdMob's signed callback arrives.
///
/// Every SDK step can fail (init, load, SSV options, show), so each one has
/// a path back to a definite [AdOutcome] — the caller's loading state never
/// gets stuck — and every loaded ad is disposed exactly once.
class RewardedAdService {
  RewardedAdService._();
  static final instance = RewardedAdService._();

  static const _loadTimeout = Duration(seconds: 20);

  bool _initialized = false;
  bool _busy = false;

  /// One ad loaded ahead of time ([preload]), so tapping "Watch an ad"
  /// plays it at once. Google expires loaded ads after an hour.
  RewardedAd? _cached;
  DateTime? _cachedAt;
  Future<void>? _preloading;
  static const _cacheLife = Duration(minutes: 55);

  /// Starts loading an ad in the background, when one is about to be
  /// needed. Does nothing if one is already loaded or loading, an ad is
  /// showing, or consent doesn't allow ads (this never shows the consent
  /// form; [show] does that if needed).
  void preload() {
    if (_busy || _preloading != null || (_cached != null && !_isStale)) return;
    if (!AdConsentService.instance.canRequestAds) return;
    _preloading = () async {
      try {
        if (!await _initialize()) return;
        final ad = await _load();
        if (ad == null) return;
        _cached?.dispose();
        _cached = ad;
        _cachedAt = DateTime.now();
      } finally {
        _preloading = null;
      }
    }();
  }

  bool get _isStale => _cachedAt == null || DateTime.now().difference(_cachedAt!) > _cacheLife;

  /// The preloaded ad if it's still fresh (waiting for one still loading),
  /// otherwise null. Hands ownership to the caller.
  Future<RewardedAd?> _takeCached() async {
    final loading = _preloading;
    if (loading != null) await loading;
    final ad = _cached;
    final stale = _isStale;
    _cached = null;
    _cachedAt = null;
    if (ad != null && stale) {
      ad.dispose();
      return null;
    }
    return ad;
  }

  Future<bool> _initialize() async {
    if (_initialized) return true;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
    } catch (e) {
      debugPrint('Mobile Ads init failed: $e');
    }
    return _initialized;
  }

  /// Loads and shows one rewarded ad for [userId] (the linked
  /// session.user.id, read by the caller right before this). Completes with
  /// [AdOutcome.rewarded] only once AdMob reports the reward earned *and*
  /// the ad is dismissed, so the caller resumes on the app's own screen.
  Future<AdOutcome> show({required String userId}) async {
    if (_busy) return AdOutcome.busy;
    _busy = true;
    try {
      final consent = AdConsentService.instance;
      if (!consent.canRequestAds) await consent.gather();
      if (!consent.canRequestAds) return AdOutcome.notAllowed;
      if (!await _initialize()) return AdOutcome.failed;

      final ad = await _takeCached() ?? await _load();
      if (ad == null) return AdOutcome.failed;

      final done = Completer<AdOutcome>();
      var earned = false;
      ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          if (!done.isCompleted) done.complete(earned ? AdOutcome.rewarded : AdOutcome.dismissed);
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          ad.dispose();
          if (!done.isCompleted) done.complete(AdOutcome.failed);
        },
      );
      try {
        await ad.setServerSideOptions(ServerSideVerificationOptions(userId: userId));
        await ad.show(onUserEarnedReward: (_, _) => earned = true);
      } catch (e) {
        // Failed before the ad took over the screen: no dismiss callback
        // will come, so dispose here.
        debugPrint('Rewarded ad setup/show failed: $e');
        ad.dispose();
        if (!done.isCompleted) done.complete(AdOutcome.failed);
      }
      return await done.future;
    } finally {
      _busy = false;
    }
  }

  /// Returns null on no-fill, error or timeout. An ad that finishes loading
  /// after the timeout is disposed instead of leaking.
  Future<RewardedAd?> _load() {
    final loaded = Completer<RewardedAd?>();
    var timedOut = false;
    final timer = Timer(_loadTimeout, () {
      timedOut = true;
      if (!loaded.isCompleted) loaded.complete(null);
    });
    try {
      RewardedAd.load(
        adUnitId: ApiConfig.rewardedAdUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            timer.cancel();
            if (timedOut || loaded.isCompleted) {
              ad.dispose();
            } else {
              loaded.complete(ad);
            }
          },
          onAdFailedToLoad: (error) {
            timer.cancel();
            debugPrint('Rewarded ad failed to load: ${error.code} ${error.message}');
            if (!loaded.isCompleted) loaded.complete(null);
          },
        ),
      );
    } catch (e) {
      timer.cancel();
      debugPrint('Rewarded ad load threw: $e');
      if (!loaded.isCompleted) loaded.complete(null);
    }
    return loaded.future;
  }
}
