import 'backend.dart';

/// Pro entitlement for the on-device screens. The source of truth is the
/// backend session (spec §6.7) — it includes store purchases (via the
/// RevenueCat webhook) plus promoter and admin grants. Offline, the last
/// session fetched this launch is used; with none, the user is treated as
/// Free.
class EntitlementService {
  Future<bool> isPro() async => HdBackend.instance.isPro;
}
