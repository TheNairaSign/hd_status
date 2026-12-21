import 'dart:async';

import 'package:flutter/material.dart';

import 'brand.dart';
import 'screens/content_screens.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/ad_consent_service.dart';
import 'services/backend.dart';
import 'services/billing_service.dart';
import 'services/onboarding_service.dart';
import 'services/quota_ledger.dart';
import 'services/temp_storage_service.dart';
import 'theme/app_theme.dart';

class HdStatusApp extends StatelessWidget {
  const HdStatusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: const _StartupGate(),
    );
  }
}

/// Launch order: Welcome (first run only) → force update (if this build is
/// below config.app.minVersionAndroid) → any policy versions not yet
/// accepted (spec §7.2) → Home. The backend starts in parallel with
/// Welcome; if it's unreachable the app still opens Home in offline mode.
class _StartupGate extends StatefulWidget {
  const _StartupGate();

  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  final _onboarding = OnboardingService();
  final _backend = HdBackend.instance;
  late final Future<void> _backendReady;

  bool? _seenWelcome;
  bool _checkedPolicies = false;

  /// Home doesn't wait on a slow network for long: after this the gate
  /// opens Home in offline mode, and banners/policies catch up when the
  /// server answers.
  bool _gaveUpWaiting = false;
  Timer? _waitTimer;

  /// The start screen stays up at least this long, so a fast launch
  /// doesn't flash it.
  static const _splashMinimum = Duration(milliseconds: 900);
  bool _splashShownLongEnough = false;

  @override
  void initState() {
    super.initState();
    Timer(_splashMinimum, () {
      if (mounted) setState(() => _splashShownLongEnough = true);
    });
    _backendReady = BillingService.instance.configure().then((_) => _backend.start());
    _backend.addListener(_onBackend);
    _onboarding.hasSeenWelcome().then((seen) {
      if (!mounted) return;
      setState(() => _seenWelcome = seen);
      if (seen) _afterWelcome();
    });
    // A reservation left over from a killed process is always stale on a
    // fresh launch, and share-output files older than 24h are past their
    // sharing grace period.
    QuotaLedger().clearStaleReservations();
    TempStorageService().cleanupOldShareFiles();
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _backend.removeListener(_onBackend);
    super.dispose();
  }

  void _onBackend() {
    if (_backend.status != BackendStatus.starting) _waitTimer?.cancel();    
    if (mounted) setState(() {});
  }

  void _goHome() {
    setState(() => _seenWelcome = true);
    _afterWelcome();
  }

  Future<void> _afterWelcome() async {
    if (_backend.status == BackendStatus.starting) {
      _waitTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _gaveUpWaiting = true);
      });
    }
    // Google UMP: refresh consent on every launch and show its form when
    // required, before any ad is requested. Not awaited: the app is usable
    // without ads, and the rewarded-ad path re-checks before loading one.
    unawaited(AdConsentService.instance.gather());
    await _backendReady;
    if (!mounted || _backend.needsForceUpdate) return;
    final pending = await _backend.pendingPolicies();
    for (final page in pending) {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PolicyUpdateScreen(page: page), fullscreenDialog: true),
      );
    }
    if (mounted) setState(() => _checkedPolicies = true);
  }

  @override
  Widget build(BuildContext context) {
    // Fades from the start screen to whatever comes next.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _current(),
    );
  }

  Widget _current() {
    if (_seenWelcome == null || !_splashShownLongEnough) {
      return const SplashScreen(key: ValueKey('splash'));
    }
    if (_seenWelcome == false) return WelcomeScreen(key: const ValueKey('welcome'), onDone: _goHome);
    if (_backend.needsForceUpdate) return const ForceUpdateScreen(key: ValueKey('update'));
    if (!_checkedPolicies && !_gaveUpWaiting && _backend.status == BackendStatus.starting) {
      // Waiting on the server: same screen, with a progress line.
      return const SplashScreen(key: ValueKey('splash'), busy: true);
    }
    return const HomeScreen(key: ValueKey('home'));
  }
}
