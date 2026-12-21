import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/brand/trueres_logo.dart';
import '../api/api_client.dart';
import '../api/api_config.dart';
import '../hd/hd_gate.dart';
import '../services/ad_consent_service.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/home/home_hero.dart';
import '../widgets/linked_number.dart';
import 'connect_screen.dart';
import 'content_screens.dart';
import 'form_screen.dart';
import 'paywall_screen.dart';

/// S12 Settings: WhatsApp connection, Pro, codes, history, help, legal and
/// account deletion (spec §3.4, §3.5, §4.6, §7, §8, §9).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _backend = HdBackend.instance;

  @override
  void initState() {
    super.initState();
    _backend.addListener(_onBackend);
    // After the first frame: refreshing can notify listeners, and initState
    // runs during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _backend.refreshAll());
  }

  @override
  void dispose() {
    _backend.removeListener(_onBackend);
    super.dispose();
  }

  void _onBackend() {
    if (mounted) setState(() {});
  }

  String get _manageUrl => Platform.isIOS ? ApiConfig.appleSubscriptionsUrl : ApiConfig.playSubscriptionsUrl;

  void _toast(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _unlink() async {
    final ok = await _confirm(
      title: 'Unlink this phone?',
      body: "HD posts won't reach your WhatsApp from this phone until you connect again. "
          'Your Pro and history stay with your number.',
      action: 'Unlink',
    );
    if (!ok) return;
    try {
      await _backend.logout();
      _toast('This phone is unlinked');
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _deleteAccount() async {
    final pro = _backend.session.user?.pro;
    final ok = await _confirm(
      title: 'Delete your account?',
      body: 'This deletes your $kAppName account, Pro grants, bonus posts, send history and referral, '
          'and unlinks every phone. It can’t be undone.'
          '${pro?.hasStoreSource ?? false ? '\n\nDeleting your account does not cancel a store subscription. Cancel it in Google Play or the App Store.' : ''}',
      action: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _backend.deleteAccount();
      if (!mounted) return;
      _toast('Your account was deleted');
      if (pro?.hasStoreSource ?? false) await HdGate.openExternal(_manageUrl);
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _applyCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Have a code?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'e.g. HDS-TOLU'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Apply')),
        ],
      ),
    );
    if (code == null || code.isEmpty) return;
    try {
      final result = await _backend.api.applyReferral(code.toUpperCase());
      await _backend.refreshAll();
      _toast(result.bonusPosts > 0
          ? 'Code applied. ${result.bonusPosts} bonus HD posts${result.promoterName != null ? ' from ${result.promoterName}' : ''}.'
          : 'Code applied.');
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<bool> _confirm({required String title, required String body, required String action, bool destructive = false}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: destructive ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error) : null,
            child: Text(action),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Settings never waits on the backend: every screen it opens fetches its
  /// own data and shows its own error + retry. If the app started offline,
  /// reconnect in the background so that retry can work.
  void _push(Widget screen) {
    if (_backend.status == BackendStatus.offline) _backend.start();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final user = _backend.session.user;
    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    final quota = _backend.quota;

    Widget action(String label, VoidCallback onTap) => OutlinedButton(onPressed: onTap, child: Text(label));

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.sm, AppSpacing.screenPadding, AppSpacing.xl),
          children: [
            const BackLink(),
            const SizedBox(height: AppSpacing.md),
            const DisplayHeadline('Settings'),
            const _Section('WhatsApp'),
            HdCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: user == null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Not connected', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(height: AppSpacing.xs),
                        Text('Connect once so HD posts can reach your own WhatsApp chat.',
                            style: TextStyle(fontSize: 14, height: 1.4, color: palette.secondaryText)),
                        const SizedBox(height: AppSpacing.md),
                        FilledButton(
                          onPressed: () => _push(const ConnectScreen()),
                          child: const Text('Connect WhatsApp'),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            WindowRing(remaining: user.windowOpen ? user.windowRemaining : Duration.zero, size: 56),
                            const SizedBox(width: AppSpacing.lg),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(user.phone,
                                      style: monoStyle(context, size: 18, color: scheme.onSurface, weight: FontWeight.w800)),
                                  const SizedBox(height: 2),
                                  Text(
                                    user.windowOpen
                                        ? 'Connected · ${formatWindow(user.windowRemaining)} left'
                                        : 'Paused · send us one message to keep posting in HD',
                                    style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w600, color: palette.secondaryText),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        // Wrap, not Row: up to three actions here, and they
                        // must reflow on narrow screens / large fonts.
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            if (!user.windowOpen || user.windowRemaining < const Duration(hours: 6))
                              action('Reconnect', () => ConnectScreen.show(context)),
                            action('Change number', () => changeWhatsAppNumber(context)),
                            action('Unlink', _unlink),
                          ],
                        ),
                      ],
                    ),
            ),
            const _Section('Plan'),
            HdCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_backend.isPro ? 'Pro' : 'Free',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 28)),
                  if (quota != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: quota.dailyAllowance == 0 ? 0 : quota.allowanceRemaining / quota.dailyAllowance,
                        minHeight: 6,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${quota.allowanceRemaining} of ${quota.dailyAllowance} HD posts left today'
                      '${quota.bonusCredits > 0 ? ' · ${quota.bonusCredits} bonus' : ''}',
                      style: monoStyle(context),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      if (_backend.isPro)
                        action('Plans & restore', () => PaywallScreen.show(context))
                      else
                        FilledButton(
                          onPressed: () => PaywallScreen.show(context),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                          child: const Text('Go Pro'),
                        ),
                      action('Manage subscription', () => HdGate.openExternal(_manageUrl)),
                    ],
                  ),
                ],
              ),
            ),
            if (user != null && (user.promoterCode != null || !user.referred)) ...[
              const _Section('Codes'),
              _Group(children: [
                if (user.promoterCode != null)
                  _Tile(
                    icon: Icons.campaign_outlined,
                    title: 'Your code',
                    trailing: Text(user.promoterCode!,
                        style: monoStyle(context, color: scheme.onSurface, weight: FontWeight.w800)),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: user.promoterCode!));
                      _toast('Code copied');
                    },
                  ),
                if (!user.referred) _Tile(icon: Icons.redeem_outlined, title: 'Have a code?', onTap: _applyCode),
              ]),
            ],
            if (user != null) ...[
              const _Section('Activity'),
              _Group(children: [
                _Tile(icon: Icons.history_rounded, title: 'Recent HD posts', onTap: () => _push(const HistoryScreen())),
              ]),
            ],
            const _Section('Help'),
            _Group(children: [
              _Tile(icon: Icons.help_outline_rounded, title: 'FAQ', onTap: () => _push(const FaqScreen())),
              _Tile(
                icon: Icons.bug_report_outlined,
                title: 'Report a bug',
                onTap: () => _push(const FormScreen(formKey: 'bug_report')),
              ),
              _Tile(
                icon: Icons.chat_bubble_outline_rounded,
                title: 'Send feedback',
                onTap: () => _push(const FormScreen(formKey: 'feedback')),
              ),
              if (AdConsentService.instance.privacyOptionsRequired)
                _Tile(
                  icon: Icons.shield_outlined,
                  title: 'Privacy choices for ads',
                  onTap: () async {
                    final error = await AdConsentService.instance.showPrivacyOptions();
                    if (error != null && mounted) _toast("Couldn't open privacy choices: $error");
                  },
                ),
            ]),
            const _Section('Legal'),
            _Group(children: [
              _Tile(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy policy',
                onTap: () => _push(const ContentPageScreen(slug: 'privacy-policy')),
              ),
              _Tile(
                icon: Icons.description_outlined,
                title: 'Terms of use',
                onTap: () => _push(const ContentPageScreen(slug: 'terms')),
              ),
            ]),
            if (user != null) ...[
              const _Section('Account'),
              _Group(children: [
                _Tile(
                  icon: Icons.delete_outline_rounded,
                  title: 'Delete my account and data',
                  destructive: true,
                  onTap: _deleteAccount,
                ),
              ]),
            ],
            const SizedBox(height: AppSpacing.xl),
            Center(
              child: Column(
                children: [
                  const TrueResLogo(size: 40),
                  const SizedBox(height: AppSpacing.sm),
                  Text('$kAppName ${_backend.appVersion}', style: monoStyle(context, size: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.sm, left: 4),
        child: Eyebrow(title),
      );
}

/// Rows grouped in one rounded card with hairline dividers.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final border = context.appPalette.border;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: border),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, this.onTap, this.trailing, this.destructive = false});

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final color = destructive ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: destructive ? color : palette.secondaryText),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
              ),
              trailing ?? Icon(Icons.chevron_right_rounded, color: palette.secondaryText),
            ],
          ),
        ),
      ),
    );
  }
}
