import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../hd/hd_gate.dart';
import '../services/backend.dart';
import '../services/billing_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';
import 'connect_screen.dart';
import 'content_screens.dart';

/// S09 Paywall on RevenueCat (spec §6). Products and prices come from the
/// store via the offering named by config.offeringId — nothing is
/// hardcoded. A purchase only unlocks Pro once the backend session says so
/// (it learns about it from RevenueCat's webhook), because the backend also
/// carries promoter/admin grants the store can't see.
class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key, this.heading = 'More HD posts with Pro'});

  final String heading;

  /// Pops `true` when the user is Pro on exit.
  static Future<bool?> show(BuildContext context, {String heading = 'More HD posts with Pro'}) {
    return Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => PaywallScreen(heading: heading), fullscreenDialog: true));
  }

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

enum _State { loading, ready, needsLink, unavailable, confirming }

class _PaywallScreenState extends State<PaywallScreen> {
  final _backend = HdBackend.instance;
  final _billing = BillingService.instance;

  _State _state = _State.loading;
  List<Package> _packages = const [];
  Package? _selected;
  bool _busy = false;
  String? _notice;

  /// iOS only: product id → eligible for its introductory free trial. On
  /// Android, Google Play only returns offers the account is eligible for.
  Map<String, bool> _iosTrialEligible = const {};

  String get _store => Platform.isIOS ? 'the App Store' : 'Google Play';
  String get _manageUrl => Platform.isIOS ? ApiConfig.appleSubscriptionsUrl : ApiConfig.playSubscriptionsUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = _State.loading);
    if (!_backend.linked) {
      setState(() => _state = _State.needsLink);
      return;
    }
    if (!_billing.available || _backend.config == null) {
      setState(() => _state = _State.unavailable);
      return;
    }
    try {
      final offering = await _billing.offering(_backend.config!.offeringId);
      final packages = [...?offering?.availablePackages]..sort((a, b) => _order(a).compareTo(_order(b)));
      if (!mounted) return;
      setState(() {
        _packages = packages;
        // Preselect the longest plan (best value per month).
        _selected = packages.isEmpty ? null : packages.last;
        _state = packages.isEmpty ? _State.unavailable : _State.ready;
      });
      if (Platform.isIOS && packages.isNotEmpty) _loadIosTrialEligibility(packages);
    } on PlatformException {
      if (mounted) setState(() => _state = _State.unavailable);
    }
  }

  Future<void> _loadIosTrialEligibility(List<Package> packages) async {
    try {
      final result = await Purchases.checkTrialOrIntroductoryPriceEligibility([
        for (final p in packages) p.storeProduct.identifier,
      ]);
      if (!mounted) return;
      setState(
        () => _iosTrialEligible = {
          for (final e in result.entries)
            e.key: e.value.status == IntroEligibilityStatus.introEligibilityStatusEligible,
        },
      );
    } on PlatformException {
      // Unknown eligibility → don't advertise a trial.
    }
  }

  /// "Free for 14 days, then ₦2,000/month", only when the store says this
  /// account can get the trial. Trials are set up in each store, not here.
  String? _trialText(Package p) {
    final product = p.storeProduct;
    String? free;
    if (Platform.isAndroid) {
      final period = product.defaultOption?.freePhase?.billingPeriod;
      if (period != null) free = _periodText(period.value, period.unit);
    } else if (Platform.isIOS) {
      final intro = product.introductoryPrice;
      if (intro != null && intro.price == 0 && (_iosTrialEligible[product.identifier] ?? false)) {
        free = _periodText(intro.periodNumberOfUnits, intro.periodUnit);
      }
    }
    if (free == null) return null;
    return 'Free for $free, then ${product.priceString}${_period(p)}';
  }

  String _periodText(int n, PeriodUnit unit) {
    final word = switch (unit) {
      PeriodUnit.day => 'day',
      PeriodUnit.week => 'week',
      PeriodUnit.month => 'month',
      PeriodUnit.year => 'year',
      _ => 'period',
    };
    return '$n $word${n == 1 ? '' : 's'}';
  }

  int _order(Package p) => switch (p.packageType) {
    PackageType.weekly => 0,
    PackageType.monthly => 1,
    PackageType.twoMonth => 2,
    PackageType.threeMonth => 3,
    PackageType.sixMonth => 4,
    PackageType.annual => 5,
    PackageType.lifetime => 6,
    _ => 7,
  };

  String _planName(Package p) => switch (p.packageType) {
    PackageType.weekly => 'Weekly',
    PackageType.monthly => 'Monthly',
    PackageType.twoMonth => '2 months',
    PackageType.threeMonth => '3 months',
    PackageType.sixMonth => '6 months',
    PackageType.annual => 'Yearly',
    PackageType.lifetime => 'Lifetime',
    _ => p.storeProduct.title,
  };

  String _period(Package p) => switch (p.packageType) {
    PackageType.weekly => '/week',
    PackageType.monthly => '/month',
    PackageType.twoMonth => '/2 months',
    PackageType.threeMonth => '/3 months',
    PackageType.sixMonth => '/6 months',
    PackageType.annual => '/year',
    PackageType.lifetime => ' once',
    _ => '',
  };

  Future<void> _connect() async {
    final ok = await ConnectScreen.show(context);
    if (ok && mounted) _load();
  }

  Future<void> _purchase() async {
    final package = _selected;
    final userId = _backend.session.user?.id;
    if (package == null) return;
    if (userId == null) {
      setState(() => _state = _State.needsLink);
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    final outcome = await _billing.purchase(package, userId: userId);
    if (!mounted) return;
    switch (outcome) {
      case PurchaseOutcome.purchased:
        await _confirmPro();
      case PurchaseOutcome.pending:
        setState(() => _notice = 'Your payment is pending. Pro switches on as soon as $_store confirms it.');
      case PurchaseOutcome.cancelled:
        break;
      case PurchaseOutcome.identityFailed:
        setState(
          () => _notice =
              "We couldn't confirm your account with $_store, so the purchase wasn't started. "
              'Check your connection and try again.',
        );
      case PurchaseOutcome.failed:
      case PurchaseOutcome.unavailable:
        setState(
          () => _notice =
              "The purchase didn't complete. If $_store shows a charge, tap Restore purchases "
              'to apply it to your account.',
        );
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Spec §6.5: the backend hears about the purchase from RevenueCat's
  /// webhook, usually within seconds — poll the session until it shows Pro.
  Future<void> _confirmPro() async {
    setState(() => _state = _State.confirming);
    final ok = await _backend.pollSession((s) => s.isPro, timeout: const Duration(seconds: 30));
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pro is ready')));
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _state = _State.ready;
        _notice =
            'Payment received. Pro can take a minute to switch on. Pull to refresh on Home, '
            'or tap Restore purchases.';
      });
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final userId = _backend.session.user?.id;
      if (userId == null) {
        setState(() => _state = _State.needsLink);
        return;
      }
      final outcome = await _billing.restore(userId: userId);
      if (!mounted) return;
      switch (outcome) {
        case RestoreOutcome.found:
          await _confirmPro();
        case RestoreOutcome.notFound:
          setState(() => _notice = 'No Pro purchase found for this $_store account.');
        case RestoreOutcome.identityFailed:
          setState(() => _notice = "We couldn't confirm your account with $_store. Try again in a moment.");
        case RestoreOutcome.unavailable:
          setState(() => _notice = "Purchases aren't set up in this build.");
      }
    } on PlatformException {
      if (mounted) setState(() => _notice = "We couldn't reach $_store. Try again in a moment.");
    } on ApiException catch (e) {
      if (mounted) setState(() => _notice = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenPadding,
            AppSpacing.sm,
            AppSpacing.screenPadding,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: palette.ink, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'PRO',
                      style: textTheme.labelLarge?.copyWith(
                        fontFamily: AppFonts.display,
                        fontWeight: FontWeight.w800,
                        color: palette.onInk,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const Spacer(),
                  SquareIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(_backend.isPro),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              DisplayHeadline(widget.heading),
              const SizedBox(height: AppSpacing.lg),
              const _Benefit(Icons.bolt_rounded, 'More HD posts every day'),
              const _Benefit(Icons.block_rounded, 'No ads to unlock posts'),
              const SizedBox(height: AppSpacing.lg),
              Expanded(child: _body(context)),
              if (_notice != null) ...[
                Text(_notice!, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
                const SizedBox(height: AppSpacing.md),
              ],
              ..._actions(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final palette = context.appPalette;
    switch (_state) {
      case _State.loading:
        return const Center(child: CircularProgressIndicator());
      case _State.confirming:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: AppSpacing.lg),
              Text('Switching on Pro…', style: TextStyle(color: palette.secondaryText)),
            ],
          ),
        );
      case _State.needsLink:
        return Text(
          'Connect your WhatsApp first. Pro is tied to your WhatsApp number, so it follows you to a new '
          'phone and we can always restore it.',
          style: TextStyle(fontSize: 14, height: 1.45, color: palette.secondaryText),
        );
      case _State.unavailable:
        return Text(
          _billing.available
              ? "Plans aren't available right now. Check your connection and try again."
              : "Purchases aren't set up in this build.",
          style: TextStyle(fontSize: 14, color: palette.secondaryText),
        );
      case _State.ready:
        return ListView(
          children: [
            if (_backend.isPro) ...[
              HdCard(child: Text(_proNote(), style: const TextStyle(fontSize: 13, height: 1.4))),
              const SizedBox(height: AppSpacing.md),
            ],
            for (final p in _packages) ...[
              _PlanTile(
                label: _planName(p),
                price: '${p.storeProduct.priceString}${_period(p)}',
                note: _trialText(p),
                selected: identical(p, _selected),
                onTap: () => setState(() => _selected = p),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Payment is charged to your $_store account when you confirm. Subscriptions renew automatically '
              'at the price and period shown unless you cancel at least 24 hours before the current period '
              'ends. Manage or cancel any time in your $_store account settings.',
              style: TextStyle(fontSize: 12, height: 1.4, color: palette.secondaryText),
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const ContentPageScreen(slug: 'privacy-policy'))),
                  child: const Text('Privacy policy'),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const ContentPageScreen(slug: 'terms'))),
                  child: const Text('Terms of use'),
                ),
              ],
            ),
          ],
        );
    }
  }

  String _proNote() {
    final pro = _backend.session.user?.pro;
    if (pro == null) return "You're on Pro.";
    if (pro.hasNonStoreGrant && pro.hasStoreSource) {
      return 'You already have Pro from a promotion, so you can cancel your $_store subscription.';
    }
    if (pro.permanent) return "You're on Pro for good.";
    final until = pro.until;
    return until == null ? "You're on Pro." : "You're on Pro until ${until.day}/${until.month}/${until.year}.";
  }

  List<Widget> _actions(BuildContext context) {
    switch (_state) {
      case _State.needsLink:
        return [PrimaryButton(label: 'Connect WhatsApp', onPressed: _connect)];
      case _State.unavailable:
        return [PrimaryButton(label: 'Try again', onPressed: _load)];
      case _State.loading:
      case _State.confirming:
        return const [];
      case _State.ready:
        final selected = _selected;
        return [
          PrimaryButton(
            label: _busy
                ? 'Processing…'
                : selected == null
                ? 'Choose a plan'
                : _trialText(selected) != null
                ? 'Start free trial'
                : 'Continue · ${selected.storeProduct.priceString}${_period(selected)}',
            onPressed: _busy || selected == null ? null : _purchase,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(onPressed: _busy ? null : _restore, child: const Text('Restore purchases')),
              TextButton(onPressed: () => HdGate.openExternal(_manageUrl), child: const Text('Manage')),
            ],
          ),
        ];
    }
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.label, required this.price, required this.selected, required this.onTap, this.note});

  final String label;
  final String price;

  /// e.g. the free-trial line, shown under the plan name.
  final String? note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final palette = context.appPalette;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: selected ? palette.ink : palette.border, width: selected ? 2 : 1),
            color: Theme.of(context).colorScheme.surface,
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? palette.ink : Colors.transparent,
                  border: Border.all(color: selected ? palette.ink : palette.border, width: 2),
                ),
                child: selected ? Icon(Icons.check_rounded, size: 14, color: palette.onInk) : null,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    if (note != null) ...[
                      const SizedBox(height: 2),
                      Text(note!, style: TextStyle(fontSize: 12, color: primary)),
                    ],
                  ],
                ),
              ),
              Text(
                price,
                style: monoStyle(
                  context,
                  size: 14,
                  color: Theme.of(context).colorScheme.onSurface,
                  weight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
