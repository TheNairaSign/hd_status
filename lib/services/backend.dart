import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../api/api_log.dart';
import '../api/api_models.dart';
import '../api/hd_api.dart';
import 'billing_service.dart';
import 'connection_reminder_service.dart';

enum BackendStatus { starting, ready, offline }

/// App-wide state for the HD Status server (install identity, remote
/// config, WhatsApp session, HD quota). Screens listen to it; nothing else
/// talks to [HdApi] for session state.
///
/// Offline is a normal state, not a crash: the on-device share path keeps
/// working without the backend.
class HdBackend extends ChangeNotifier {
  HdBackend._()
      : _storage = const FlutterSecureStorage() {
    api = HdApi(ApiClient(baseUrl: ApiConfig.baseUrl, tokenProvider: _token));
  }

  static final instance = HdBackend._();

  static const _tokenKey = 'hd_install_token';
  static const _pendingCodeKey = 'hd_pending_referral_code';
  static const _acceptedPrefix = 'hd_policy_accepted_';
  static const _devPhoneKey = 'hd_dev_phone';

  final FlutterSecureStorage _storage;
  late final HdApi api;

  String? _cachedToken;
  BackendStatus status = BackendStatus.starting;
  RemoteConfig? config;
  Session session = const Session.unlinked();
  Quota? quota;
  String appVersion = '0.0.0';

  /// Widget tests run without a server; this keeps [start] from making
  /// real network calls there.
  @visibleForTesting
  static bool offlineForTests = false;

  bool get isPro => session.isPro;
  bool get linked => session.linked;
  bool get windowOpen => session.windowOpen;

  /// HD posting is usable at all: server reachable, not in maintenance,
  /// enabled for this market.
  bool get hdAvailable =>
      status == BackendStatus.ready &&
      config != null &&
      !config!.maintenanceMode &&
      config!.serverHdEnabled &&
      (quota?.next != QuotaNext.unavailable);

  bool get needsForceUpdate {
    final min = config?.minVersionAndroid;
    if (min == null || !Platform.isAndroid) return false;
    return compareVersions(appVersion, min) < 0;
  }

  Future<String?> _token() async => _cachedToken ??= await _storage.read(key: _tokenKey);

  /// Registers on first launch, then loads config + session (spec §2).
  /// Never throws — a failure leaves [status] at offline.
  Future<void> start() async {
    status = BackendStatus.starting;
    // start() can be reached from a screen's initState (Settings →
    // refreshAll() while offline), i.e. during a build. Notifying
    // synchronously there makes listeners like the startup gate call
    // setState mid-build, which Flutter rejects. Yield first so the
    // notification lands after the current build.
    await Future<void>.value();
    notifyListeners();
    if (offlineForTests) {
      status = BackendStatus.offline;
      notifyListeners();
      return;
    }
    try {
      appVersion = (await PackageInfo.fromPlatform()).version;
      if (await _token() == null) await _register();
      config = await api.config(country: ui.PlatformDispatcher.instance.locale.countryCode);
      await _loadSession();
      if (linked) await _loadQuotaQuietly();
      status = BackendStatus.ready;
    } catch (e) {
      // Not just ApiException: secure storage, package info or the install
      // referrer can also fail on some devices, and none of that may stop
      // the on-device path from opening.
      debugPrint('Backend start failed: $e');
      status = BackendStatus.offline;
    }
    notifyListeners();
  }

  Future<void> _register() async {
    String? model;
    String? os;
    if (Platform.isAndroid) {
      // Read natively (MainActivity's install channel) rather than via
      // device_info_plus, whose iOS code needs the iOS 26.1 SDK to compile.
      try {
        final info = await const MethodChannel('com.example.hd_status/install')
            .invokeMapMethod<String, String>('deviceInfo');
        model = info?['model'];
        os = info?['osVersion'];
      } catch (_) {}
    }
    final result = await api.registerInstall(
      platform: Platform.isAndroid ? 'android' : Platform.operatingSystem,
      appVersion: appVersion,
      deviceModel: model,
      osVersion: os,
      referralCode: await _installReferralCode(),
    );
    await _storage.write(key: _tokenKey, value: result.token);
    _cachedToken = result.token;
  }

  /// Spec §2.1: the referral code arrives as utm_source in the Play Install
  /// Referrer, e.g. `utm_source=HDS-TOLU`.
  Future<String?> _installReferralCode() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await const MethodChannel('com.example.hd_status/install')
          .invokeMethod<String>('installReferrer')
          .timeout(const Duration(seconds: 5));
      if (raw == null || raw.isEmpty) return null;
      final source = Uri.splitQueryString(raw)['utm_source'];
      return (source != null && source.toUpperCase().startsWith('HDS-')) ? source : null;
    } catch (_) {
      return null;
    }
  }

  /// GET /v1/session never needs linking, so a 401 here means the install
  /// token itself is unknown (spec §1) — register again, once.
  Future<void> _loadSession() async {
    try {
      session = await api.session();
    } on ApiException catch (e) {
      if (e.code != ApiErrorCode.unauthorized) rethrow;
      await _storage.delete(key: _tokenKey);
      _cachedToken = null;
      await _register();
      session = await api.session();
    }
    final user = session.user;
    if (user != null) await BillingService.instance.logIn(user.id);
    // Every session change can move the 24-hour window.
    unawaited(ConnectionReminderService.instance.sync(session));
  }

  Future<void> _loadQuotaQuietly() async {
    try {
      quota = await api.quota();
    } on ApiException {
      quota = null;
    }
  }

  Future<Session> refreshSession() async {
    await _loadSession();
    if (status != BackendStatus.ready && config != null) status = BackendStatus.ready;
    notifyListeners();
    return session;
  }

  Future<Quota> refreshQuota() async {
    final q = await api.quota();
    quota = q;
    notifyListeners();
    return q;
  }

  /// Refreshes session + quota together, swallowing network errors (used on
  /// resume / pull-to-refresh where a failure shouldn't interrupt anything).
  Future<void> refreshAll() async {
    if (config == null) return start();
    try {
      await _loadSession();
      if (linked) await _loadQuotaQuietly();
      status = BackendStatus.ready;
    } on ApiException {
      // Keep the last known state.
    }
    notifyListeners();
  }

  // ---- Linking (spec §3.2/3.3) ----

  Future<String?> pendingReferralCode() async =>
      (await SharedPreferences.getInstance()).getString(_pendingCodeKey);

  Future<void> setPendingReferralCode(String? code) async {
    final prefs = await SharedPreferences.getInstance();
    if (code == null || code.isEmpty) {
      await prefs.remove(_pendingCodeKey);
    } else {
      await prefs.setString(_pendingCodeKey, code.trim().toUpperCase());
    }
  }

  Future<LinkStart> startLink() async {
    final link = await api.startLink(referralCode: await pendingReferralCode());
    await setPendingReferralCode(null);
    return link;
  }

  /// Polls GET /v1/session every 2 s until [done] holds or [timeout]
  /// passes. Returns whether it succeeded.
  Future<bool> pollSession(
    bool Function(Session s) done, {
    Duration timeout = const Duration(seconds: 60),
    Duration every = const Duration(seconds: 2),
    bool Function()? cancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    final report = lastPoll = PollReport();
    while (DateTime.now().isBefore(deadline)) {
      if (cancelled?.call() ?? false) return false;
      report.attempts++;
      try {
        final s = await refreshSession();
        report.lastSession = s;
        report.lastError = null;
        ApiLog.instance.note('session check ${report.attempts}: linked=${s.linked} '
            'windowOpen=${s.windowOpen} windowExpiresAt=${s.user?.windowExpiresAt?.toIso8601String()}');
        if (done(s)) {
          ApiLog.instance.note('session check succeeded after ${report.attempts} attempt(s)');
          await _loadQuotaQuietly();
          notifyListeners();
          return true;
        }
      } on ApiException catch (e) {
        // Transient — keep polling until the deadline, but remember it so
        // the UI can tell "server unreachable" from "message not received".
        report.lastError = e;
        report.failedAttempts++;
        ApiLog.instance.note('session check ${report.attempts} failed: ${e.status} ${e.code} ${e.message}');
        notifyListeners();
      }
      await Future<void>.delayed(every);
    }
    ApiLog.instance.note('session checks timed out: ${report.attempts} attempt(s), '
        '${report.failedAttempts} failed, last linked=${report.lastSession?.linked} '
        'windowOpen=${report.lastSession?.windowOpen}');
    return false;
  }

  /// What the most recent [pollSession] saw.
  PollReport? lastPoll;

  // ---- Dev-only linking (spec §11.1) ----

  /// The number last used with [devInbound], so reconnects don't ask again.
  Future<String?> devPhone() async => (await SharedPreferences.getInstance()).getString(_devPhoneKey);

  /// Stands in for Meta's webhook on the dev backend: tells the server
  /// [phone] sent [text] to the bot. A link-code text links this install;
  /// any other text refreshes the 24h window.
  Future<void> devInbound({required String phone, required String text}) async {
    assert(ApiConfig.devRoutes, 'dev routes are off in this build');
    await (await SharedPreferences.getInstance()).setString(_devPhoneKey, phone);
    ApiLog.instance.note('POST /dev/inbound as $phone: "$text"');
    await api.devInbound(from: phone, text: text);
  }

  /// Spec §3.3: the link to re-open the 24h window. Falls back to a plain
  /// chat link if the session didn't include one.
  String? get reconnectLink => session.reconnectLink ?? config?.chatLink;

  /// Unlinks this phone from its WhatsApp number (spec §3.5). Also forgets
  /// the number typed for dev linking, so the next connect starts blank.
  Future<void> logout() async {
    await api.logout();
    await BillingService.instance.logOut();
    await (await SharedPreferences.getInstance()).remove(_devPhoneKey);
    session = const Session.unlinked();
    unawaited(ConnectionReminderService.instance.sync(session));
    quota = null;
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    await api.deleteMe();
    await BillingService.instance.logOut();
    session = const Session.unlinked();
    unawaited(ConnectionReminderService.instance.sync(session));
    quota = null;
    notifyListeners();
  }

  // ---- Policies (spec §7.2) ----

  /// Pages whose current version this install hasn't accepted yet. Checks
  /// the local record first so a launch only hits the network for pages
  /// that actually changed.
  Future<List<ContentPage>> pendingPolicies() async {
    final pages = config?.pages ?? const {};
    if (pages.isEmpty) return const [];
    final prefs = await SharedPreferences.getInstance();
    final pending = <ContentPage>[];
    for (final entry in pages.entries) {
      final accepted = prefs.getInt('$_acceptedPrefix${entry.key}') ?? 0;
      if (accepted >= entry.value.version) continue;
      try {
        final page = await api.page(entry.key);
        if ((page.acceptedVersion ?? 0) >= page.version) {
          await prefs.setInt('$_acceptedPrefix${entry.key}', page.version);
        } else {
          pending.add(page);
        }
      } on ApiException {
        // Can't check right now — don't block the app on it.
      }
    }
    return pending;
  }

  Future<void> acceptPolicy(ContentPage page) async {
    await api.acceptPage(page.slug, page.version);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('$_acceptedPrefix${page.slug}', page.version);
  }
}

class PollReport {
  int attempts = 0;
  int failedAttempts = 0;
  Session? lastSession;
  ApiException? lastError;

  /// Every check failed — the server was never actually asked successfully.
  bool get allFailed => attempts > 0 && failedAttempts == attempts;
}

/// Dotted numeric version compare ("1.0.10" > "1.0.9"). Non-numeric parts
/// count as 0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < (pa.length > pb.length ? pa.length : pb.length); i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
