import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../hd/hd_gate.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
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
    _backend.refreshAll();
  }

  @override
  void dispose() {
    _backend.removeListener(_onBackend);
    super.dispose();
  }

  void _onBackend() {
    if (mounted) setState(() {});
  }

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
      body: 'This deletes your HD Status account, Pro grants, bonus posts, send history and referral, '
          'and unlinks every phone. It can’t be undone.'
          '${pro?.hasStoreSource ?? false ? '\n\nDeleting your account does not cancel a Google Play subscription. Cancel it in Google Play.' : ''}',
      action: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _backend.deleteAccount();
      if (!mounted) return;
      _toast('Your account was deleted');
      if (pro?.hasStoreSource ?? false) await HdGate.openExternal(ApiConfig.playSubscriptionsUrl);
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

  void _push(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final user = _backend.session.user;
    final online = _backend.status == BackendStatus.ready;
    final palette = context.appPalette;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding, vertical: AppSpacing.sm),
        children: [
          const _Section('WhatsApp'),
          HdCard(
            child: user == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Not connected', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: AppSpacing.xs),
                      Text('Connect once so HD posts can reach your own WhatsApp chat.',
                          style: TextStyle(fontSize: 13, color: palette.secondaryText)),
                      const SizedBox(height: AppSpacing.sm),
                      TextButton(
                        onPressed: online ? () => ConnectScreen.show(context) : null,
                        child: const Text('Connect WhatsApp'),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user.phone, style: monoStyle(context, size: 17, color: Theme.of(context).colorScheme.onSurface, weight: FontWeight.w600)),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        user.windowOpen
                            ? 'Connected · ${formatWindow(user.windowRemaining)} left'
                            : 'Paused · send us one message to keep posting in HD',
                        style: TextStyle(fontSize: 13, color: palette.secondaryText),
                      ),
                      Row(
                        children: [
                          if (!user.windowOpen || user.windowRemaining < const Duration(hours: 6))
                            TextButton(onPressed: () => ConnectScreen.show(context), child: const Text('Reconnect')),
                          TextButton(onPressed: _unlink, child: const Text('Unlink this phone')),
                        ],
                      ),
                    ],
                  ),
          ),
          const _Section('Plan'),
          HdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_backend.isPro ? 'Pro' : 'Free', style: const TextStyle(fontWeight: FontWeight.w600)),
                if (_backend.quota != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${_backend.quota!.allowanceRemaining} of ${_backend.quota!.dailyAllowance} HD posts left today'
                    '${_backend.quota!.bonusCredits > 0 ? ' · ${_backend.quota!.bonusCredits} bonus' : ''}',
                    style: TextStyle(fontSize: 13, color: palette.secondaryText),
                  ),
                ],
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () => PaywallScreen.show(context),
                      child: Text(_backend.isPro ? 'Plans & restore' : 'Go Pro'),
                    ),
                    TextButton(
                      onPressed: () => HdGate.openExternal(ApiConfig.playSubscriptionsUrl),
                      child: const Text('Manage subscription'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (user != null && (user.promoterCode != null || !user.referred)) ...[
            const _Section('Codes'),
            if (user.promoterCode != null)
              _Tile(
                icon: Icons.campaign_outlined,
                title: 'Your code',
                trailing: Text(user.promoterCode!, style: monoStyle(context, color: Theme.of(context).colorScheme.onSurface, weight: FontWeight.w700)),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: user.promoterCode!));
                  _toast('Code copied');
                },
              ),
            if (!user.referred)
              _Tile(icon: Icons.redeem_outlined, title: 'Have a code?', onTap: _applyCode),
          ],
          if (user != null) ...[
            const _Section('Activity'),
            _Tile(icon: Icons.history_rounded, title: 'Recent HD posts', onTap: () => _push(const HistoryScreen())),
          ],
          const _Section('Help'),
          _Tile(icon: Icons.help_outline_rounded, title: 'FAQ', onTap: online ? () => _push(const FaqScreen()) : null),
          _Tile(
            icon: Icons.bug_report_outlined,
            title: 'Report a bug',
            onTap: online ? () => _push(const FormScreen(formKey: 'bug_report')) : null,
          ),
          _Tile(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Send feedback',
            onTap: online ? () => _push(const FormScreen(formKey: 'feedback')) : null,
          ),
          const _Section('Legal'),
          _Tile(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy policy',
            onTap: online ? () => _push(const ContentPageScreen(slug: 'privacy-policy')) : null,
          ),
          _Tile(
            icon: Icons.description_outlined,
            title: 'Terms of use',
            onTap: online ? () => _push(const ContentPageScreen(slug: 'terms')) : null,
          ),
          if (user != null) ...[
            const _Section('Account'),
            _Tile(
              icon: Icons.delete_outline_rounded,
              title: 'Delete my account and data',
              destructive: true,
              onTap: _deleteAccount,
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          Center(child: Text('HD Status ${_backend.appVersion}', style: monoStyle(context, size: 12))),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.sm),
        child: Eyebrow(title),
      );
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
    final color = destructive ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color ?? context.appPalette.secondaryText),
      title: Text(title, style: TextStyle(color: color)),
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}
