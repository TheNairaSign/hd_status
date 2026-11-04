import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Google's User Messaging Platform (UMP) consent flow, required before
/// requesting ads where consent applies (EEA/UK and similar). The forms and
/// their wording come from the AdMob dashboard's privacy messages; if the
/// owner hasn't set those up there, UMP has nothing to show.
///
/// Flow per Google's Flutter guide: refresh consent info on every launch,
/// show the form if required, then only request ads when [canRequestAds].
class AdConsentService extends ChangeNotifier {
  AdConsentService._();
  static final instance = AdConsentService._();

  bool _canRequestAds = false;
  bool _privacyOptionsRequired = false;
  Future<void>? _inFlight;

  bool get canRequestAds => _canRequestAds;

  /// Show a "Privacy options" entry in Settings when this is true.
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  /// Refreshes consent info and shows the consent form if one is required.
  /// Safe to call repeatedly; concurrent calls share one run. Never throws.
  Future<void> gather() => _inFlight ??= _gather().whenComplete(() => _inFlight = null);

  Future<void> _gather() async {
    try {
      final updated = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => updated.complete(),
        (error) {
          debugPrint('UMP consent info update failed: ${error.message}');
          updated.complete();
        },
      );
      await updated.future;

      final dismissed = Completer<void>();
      await ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (error != null) debugPrint('UMP consent form error: ${error.message}');
        if (!dismissed.isCompleted) dismissed.complete();
      });
      await dismissed.future;
    } catch (e) {
      // A missing/failed UMP setup must not break the app; ads just stay off
      // until consent can be determined.
      debugPrint('UMP consent flow failed: $e');
    }
    await _refreshState();
  }

  Future<void> _refreshState() async {
    try {
      _canRequestAds = await ConsentInformation.instance.canRequestAds();
      _privacyOptionsRequired = await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (e) {
      debugPrint('UMP state read failed: $e');
    }
    notifyListeners();
  }

  /// Opens Google's privacy options form so the user can change their
  /// choice. Returns an error message, or null on success.
  Future<String?> showPrivacyOptions() async {
    final done = Completer<String?>();
    try {
      await ConsentForm.showPrivacyOptionsForm((error) {
        if (!done.isCompleted) done.complete(error?.message);
      });
    } catch (e) {
      if (!done.isCompleted) done.complete('$e');
    }
    final result = await done.future;
    await _refreshState();
    return result;
  }
}
