import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../api/api_config.dart';

enum PurchaseOutcome {
  purchased,
  cancelled,
  pending,
  failed,
  unavailable,

  /// RevenueCat couldn't be confirmed as the linked backend user, so the
  /// purchase wasn't started (it could otherwise land on the wrong account).
  identityFailed,
}

enum RestoreOutcome { found, notFound, identityFailed, unavailable }

/// RevenueCat wrapper (spec §6). The store only *starts* a purchase; whether
/// the user is Pro is always read back from the backend session, which also
/// knows about promoter/admin grants the store doesn't.
class BillingService {
  BillingService._();
  static final instance = BillingService._();

  /// The dashboard entitlement for Pro (RevenueCat project HD_Status).
  static const proEntitlement = 'hd_status_pro';

  bool _configured = false;
  String? _loggedInAs;

  /// False when no RevenueCat key was supplied for this platform at build
  /// time (or it was a Test Store key in a release build).
  bool get available => _configured;

  String get _platformKey {
    if (Platform.isAndroid) return ApiConfig.revenueCatAndroidKey;
    if (Platform.isIOS) return ApiConfig.revenueCatIosKey;
    return '';
  }

  Future<void> configure() async {
    final key = _platformKey;
    if (_configured || key.isEmpty) return;
    // RevenueCat's SDK deliberately shows "This app is using a test API
    // key" and closes the app when a Test Store key (test_…) is used in a
    // release build. Refuse it here so a tester release degrades to
    // "purchases aren't set up" instead of closing on launch.
    if (!kDebugMode && key.startsWith('test_')) {
      debugPrint('RevenueCat: Test Store key ignored in a release build');
      return;
    }
    try {
      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
      await Purchases.configure(PurchasesConfiguration(key));
      _configured = true;
    } on PlatformException catch (e) {
      debugPrint('RevenueCat configure failed: ${e.message}');
    }
  }

  /// Spec §6.3: purchases are attributed to the backend user id, so every
  /// subscription maps to a WhatsApp number. Returns whether RevenueCat now
  /// reports exactly that user. Also handles switching accounts: logging in
  /// as a different id moves RevenueCat to it.
  Future<bool> logIn(String userId) async {
    if (!_configured) return false;
    if (_loggedInAs == userId) return true;
    try {
      await Purchases.logIn(userId);
      final confirmed = await Purchases.appUserID == userId;
      _loggedInAs = confirmed ? userId : null;
      return confirmed;
    } on PlatformException catch (e) {
      debugPrint('RevenueCat logIn failed: ${e.message}');
      _loggedInAs = null;
      return false;
    }
  }

  /// [logIn] with one retry, for right before a purchase or restore.
  Future<bool> _ensureIdentity(String userId) async =>
      await logIn(userId) || await logIn(userId);

  Future<void> logOut() async {
    if (!_configured || _loggedInAs == null) return;
    try {
      await Purchases.logOut();
    } on PlatformException {
      // Already anonymous — nothing to undo.
    }
    _loggedInAs = null;
  }

  /// The offering named by config.offeringId (spec §6.4), falling back to
  /// RevenueCat's current offering. Prices come from the store — never
  /// hardcoded.
  Future<Offering?> offering(String offeringId) async {
    if (!_configured) return null;
    final offerings = await Purchases.getOfferings();
    return offerings.getOffering(offeringId) ?? offerings.current;
  }

  /// Purchases [package] for the linked backend user [userId]. Refuses to
  /// start unless RevenueCat is confirmed to be that user.
  Future<PurchaseOutcome> purchase(Package package, {required String userId}) async {
    if (!_configured) return PurchaseOutcome.unavailable;
    if (!await _ensureIdentity(userId)) return PurchaseOutcome.identityFailed;
    try {
      await Purchases.purchase(PurchaseParams.package(package));
      return PurchaseOutcome.purchased;
    } on PlatformException catch (e) {
      return switch (PurchasesErrorHelper.getErrorCode(e)) {
        PurchasesErrorCode.purchaseCancelledError => PurchaseOutcome.cancelled,
        PurchasesErrorCode.paymentPendingError => PurchaseOutcome.pending,
        _ => PurchaseOutcome.failed,
      };
    }
  }

  /// Restores store purchases onto [userId]. [RestoreOutcome.found] only
  /// means the store has an active Pro entitlement; Pro itself still comes
  /// from the backend session.
  Future<RestoreOutcome> restore({required String userId}) async {
    if (!_configured) return RestoreOutcome.unavailable;
    if (!await _ensureIdentity(userId)) return RestoreOutcome.identityFailed;
    final info = await Purchases.restorePurchases();
    return info.entitlements.active.containsKey(proEntitlement) ? RestoreOutcome.found : RestoreOutcome.notFound;
  }
}
