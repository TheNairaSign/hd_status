import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../api/api_config.dart';

enum AdOutcome { rewarded, dismissed, failed }

/// Rewarded ads with AdMob server-side verification (spec §5). The app
/// never grants itself a reward: it only shows the ad with SSV userId set,
/// and the backend credits the post when AdMob's signed callback arrives.
class RewardedAdService {
  RewardedAdService._();
  static final instance = RewardedAdService._();

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    await MobileAds.instance.initialize();
    _initialized = true;
  }

  /// Loads and shows one rewarded ad. Completes with [AdOutcome.rewarded]
  /// only once AdMob reports the user earned the reward *and* the ad is
  /// dismissed, so the caller resumes on the app's own screen.
  Future<AdOutcome> show({required String userId}) async {
    await initialize();

    final ad = await _load();
    if (ad == null) return AdOutcome.failed;

    final done = Completer<AdOutcome>();
    var earned = false;

    await ad.setServerSideOptions(ServerSideVerificationOptions(userId: userId));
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
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    return done.future;
  }

  Future<RewardedAd?> _load() {
    final loaded = Completer<RewardedAd?>();
    RewardedAd.load(
      adUnitId: ApiConfig.rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: loaded.complete,
        onAdFailedToLoad: (_) => loaded.complete(null),
      ),
    );
    return loaded.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
  }
}
