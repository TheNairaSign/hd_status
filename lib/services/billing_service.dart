import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../api/api_config.dart';

enum PurchaseOutcome { purchased, cancelled, pending, failed, unavailable }

/// RevenueCat wrapper (spec §6). The store only *starts* a purchase; whether
/// the user is Pro is always read back from the backend session, which also
/// knows about promoter/admin grants the store doesn't.
class BillingService {
  BillingService._();
  static final instance = BillingService._();

  bool _configured = false;
  String? _loggedInAs;

  /// False when no RevenueCat key was supplied at build time, or off
  /// Android (iOS products aren't set up yet).
  bool get available => _configured;

  Future<void> configure() async {
    if (_configured || !Platform.isAndroid || ApiConfig.revenueCatAndroidKey.isEmpty) return;
    // RevenueCat's SDK deliberately shows "This app is using a test API
    // key" and closes the app when a Test Store key (test_…) is used in a
    // release build. Refuse it here so a tester release degrades to
    // "purchases aren't set up" instead of closing on launch.
    if (!kDebugMode && ApiConfig.revenueCatAndroidKey.startsWith('test_')) {
      debugPrint('RevenueCat: Test Store key ignored in a release build');
      return;
    }
    try {
      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
      await Purchases.configure(PurchasesConfiguration(ApiConfig.revenueCatAndroidKey));
      _configured = true;
    } on PlatformException catch (e) {
      debugPrint('RevenueCat configure failed: ${e.message}');
    }
  }

  /// Spec §6.3: purchases are attributed to the backend user id, so every
  /// subscription maps to a WhatsApp number.
  Future<void> logIn(String userId) async {
    if (!_configured || _loggedInAs == userId) return;
    try {
      await Purchases.logIn(userId);
      _loggedInAs = userId;
    } on PlatformException catch (e) {
      debugPrint('RevenueCat logIn failed: ${e.message}');
    }
  }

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

  Future<PurchaseOutcome> purchase(Package package) async {
    if (!_configured) return PurchaseOutcome.unavailable;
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

  /// Returns true if the store reports an active entitlement after restoring.
  Future<bool> restore() async {
    if (!_configured) return false;
    final info = await Purchases.restorePurchases();
    return info.entitlements.active.isNotEmpty;
  }
}
