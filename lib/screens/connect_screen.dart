import 'dart:async';

import 'package:flutter/material.dart';

import '../brand.dart';
import '../api/api_client.dart';
import '../api/api_config.dart';
import '../api/api_models.dart';
import '../hd/hd_gate.dart';
import '../services/backend.dart';
import '../services/connection_reminder_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/connect_preview.dart';
import '../widgets/dev_connect.dart';
import '../widgets/primary_button.dart';
import 'hd_post_flow_screen.dart' show waitFailureCopy;

/// Standalone Connect / Reconnect WhatsApp (from Settings and the paywall,
/// which requires a linked number — spec §6.3). The post flow has its own
/// inline copy of these steps so a post never leaves its screen. Pops `true`
/// once the session is linked with an open window.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  static Future<bool> show(BuildContext context) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const ConnectScreen()));
    return ok ?? false;
  }

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

enum _Step { intro, waiting, failed, connected }

class _ConnectScreenState extends State<ConnectScreen> with WidgetsBindingObserver {
  final _backend = HdBackend.instance;
  _Step _step = _Step.intro;
  LinkStart? _link;
  bool _awaitingResume = false;
  bool _polling = false;
  DateTime? _deadline;
  Timer? _ticker;

  bool get _reconnect => _backend.linked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_reconnect) _loadLink();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _loadLink() async {
    try {
      final link = await _backend.startLink();
      if (mounted) setState(() => _link = link);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _open() async {
    String? url;
    if (_reconnect) {
      url = _backend.reconnectLink;
    } else {
      if (_link == null || (_link!.expiresAt?.isBefore(DateTime.now()) ?? true)) await _loadLink();
      url = _link?.waLink;
    }
    if (url == null) return;
    if (!await HdGate.openExternal(url)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text("We couldn't open WhatsApp. Is it installed on this phone?")));
      }
      return;
    }
    setState(() {
      _step = _Step.waiting;
      _awaitingResume = true;
    });
  }

  /// Dev backend: the /dev/inbound call to make once the user is back
  /// from WhatsApp (standing in for the webhook the dev backend lacks).
  ({String phone, String text})? _pendingDevInbound;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingResume) {
      _awaitingResume = false;
      if (_pendingDevInbound != null) {
        _completeDevInbound();
      } else {
        _poll();
      }
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    _deadline = DateTime.now().add(const Duration(seconds: 60));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    setState(() => _step = _Step.waiting);
    final ok = await _backend.pollSession((s) => s.linked && s.windowOpen, cancelled: () => !mounted);
    _ticker?.cancel();
    _polling = false;
    if (!mounted) return;
    setState(() => _step = ok ? _Step.connected : _Step.failed);
    if (ok) unawaited(ConnectionReminderService.instance.askPermissionOnce());
  }

  /// Dev backend: opens WhatsApp with the message typed, so pressing Send
  /// really opens Meta's 24-hour window; when the user is back, POST
  /// /dev/inbound with their number stands in for the webhook (spec §11.1).
  Future<void> _devConnect(String phone) async {
    String text;
    String? url;
    if (_reconnect) {
      url = _backend.reconnectLink;
      text = Uri.tryParse(url ?? '')?.queryParameters['text'] ?? 'Hi $kChatName, reconnect me';
    } else {
      if (_link == null || (_link!.expiresAt?.isBefore(DateTime.now()) ?? true)) await _loadLink();
      final link = _link;
      if (link == null) return;
      text = link.prefilledText;
      url = link.waLink;
    }
    _pendingDevInbound = (phone: phone, text: text);
    final opened = url != null && await HdGate.openExternal(url);
    if (!mounted) return;
    if (opened) {
      setState(() {
        _step = _Step.waiting;
        _awaitingResume = true;
      });
    } else {
      // No WhatsApp here (e.g. an emulator): link on the backend anyway.
      await _completeDevInbound();
    }
  }

  Future<void> _completeDevInbound() async {
    final pending = _pendingDevInbound;
    if (pending == null) return;
    try {
      await _backend.devInbound(phone: pending.phone, text: pending.text);
      _pendingDevInbound = null;
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        setState(() => _step = _Step.intro);
      }
      return;
    }
    _poll();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final textTheme = Theme.of(context).textTheme;
    final primary = Theme.of(context).colorScheme.primary;

    final (String title, String body) = switch (_step) {
      _Step.intro =>
        _reconnect
            ? ('Reconnect your WhatsApp', 'Send us one message to keep posting in HD.')
            : ('Connect your WhatsApp', 'Send us one message so HD posts can reach your WhatsApp.'),
      _Step.waiting => (
        'Waiting for your message…',
        "Press Send in WhatsApp, then come back here. We'll keep checking for up to 60 seconds.",
      ),
      _Step.failed => waitFailureCopy(_backend.lastPoll),
      _Step.connected => (
        'WhatsApp connected',
        "WhatsApp only lets us send to you for 24 hours after your last message. We'll remind you before it runs out.",
      ),
    };

    final secs = _deadline == null ? 60 : _deadline!.difference(DateTime.now()).inSeconds.clamp(0, 60);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BackLink(onTap: () => Navigator.of(context).pop(_step == _Step.connected)),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          switch (_step) {
                            _Step.waiting => const SizedBox(
                              width: 40,
                              height: 40,
                              child: CircularProgressIndicator(strokeWidth: 3),
                            ),
                            _Step.connected => Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(Icons.check_rounded, color: primary),
                            ),
                            _Step.failed => Icon(Icons.error_outline_rounded, size: 40, color: palette.secondaryText),
                            _Step.intro => Icon(Icons.chat_outlined, size: 40, color: primary),
                          },
                          const SizedBox(height: AppSpacing.lg),
                          Text(title, style: textTheme.headlineSmall?.copyWith(fontSize: 28)),
                          const SizedBox(height: AppSpacing.sm),
                          Text(body, style: TextStyle(fontSize: 14, height: 1.45, color: palette.secondaryText)),
                          const SizedBox(height: AppSpacing.lg),
                          if (_step == _Step.intro)
                            ConnectMessagePreview(
                              message: _reconnect
                                  ? (Uri.tryParse(_backend.reconnectLink ?? '')?.queryParameters['text'] ??
                                      'Hi $kChatName, reconnect me')
                                  : (_link?.prefilledText ?? ''),
                              // In dev builds the number field below is needed first.
                              onTap: ApiConfig.devRoutes || (!_reconnect && _link == null) ? null : _open,
                            ),
                          if (_step == _Step.waiting && _polling)
                            HdCard(
                              child: Row(
                                children: [
                                  Text('Checking', style: monoStyle(context)),
                                  const Spacer(),
                                  Text('0:${secs.toString().padLeft(2, '0')} left', style: monoStyle(context)),
                                ],
                              ),
                            ),
                          if (_step == _Step.connected)
                            HdCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Eyebrow('Connected WhatsApp'),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    _backend.session.user?.phone ?? '',
                                    style: monoStyle(
                                      context,
                                      size: 19,
                                      color: Theme.of(context).colorScheme.onSurface,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    'Connected · ${formatWindow(_backend.session.user?.windowRemaining ?? Duration.zero)} left',
                                    style: TextStyle(fontSize: 13, color: palette.secondaryText),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_step == _Step.connected)
                PrimaryButton(label: 'Done', onPressed: () => Navigator.of(context).pop(true))
              else if (ApiConfig.devRoutes) ...[
                if (_step == _Step.intro)
                  DevConnectPanel(label: 'Open WhatsApp and send', onConnect: _devConnect)
                else if (_step == _Step.failed) ...[
                  PrimaryButton(label: 'Try again', onPressed: () => setState(() => _step = _Step.intro)),
                  SecondaryButton(label: 'Check again', onPressed: _poll),
                ] else
                  OutlineActionButton(label: 'Open WhatsApp again', onPressed: _open),
              ] else if (_step == _Step.intro)
                PrimaryButton(label: 'Open WhatsApp and send', onPressed: (_reconnect || _link != null) ? _open : null)
              else ...[
                OutlineActionButton(label: 'Open WhatsApp again', onPressed: _open),
                if (_step == _Step.failed) SecondaryButton(label: 'Check again', onPressed: _poll),
              ],
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}
