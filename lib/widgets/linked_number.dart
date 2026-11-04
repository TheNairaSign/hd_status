import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../screens/connect_screen.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import 'hd_widgets.dart';

/// Switches HD posts to a different WhatsApp number: confirm, unlink this
/// phone (POST /v1/logout), then connect the new number. Returns true when
/// the new number ended up linked. If the user backs out of connecting,
/// the phone stays unlinked and the next post asks to connect.
Future<bool> changeWhatsAppNumber(BuildContext context) async {
  final backend = HdBackend.instance;
  final current = backend.session.user?.phone;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Change WhatsApp number?'),
      content: Text(
        'HD posts will go to the new number instead${current == null ? '' : ' of $current'}. '
        'Pro, bonus posts and history belong to each number, so they stay with the old one.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change number')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await backend.logout();
  } on ApiException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
  if (!context.mounted) return false;
  return ConnectScreen.show(context);
}

/// "Sending to +234802 ••• 5168 · Connected · 23h left   Change" — shown on
/// later uploads so it's clear which chat the HD post will land in. Renders
/// nothing until a number is linked (the first post connects one).
class LinkedNumberCard extends StatelessWidget {
  const LinkedNumberCard({super.key, this.enabled = true});

  /// Off while the caller is busy (e.g. mid-post), to avoid switching
  /// numbers under an in-flight action.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final backend = HdBackend.instance;
    return ListenableBuilder(
      listenable: backend,
      builder: (context, _) {
        final user = backend.session.user;
        if (!backend.linked || user == null) return const SizedBox.shrink();
        final palette = context.appPalette;
        final primary = Theme.of(context).colorScheme.primary;
        final open = user.windowOpen;
        return HdCard(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Eyebrow('Sending to'),
                    const SizedBox(height: 2),
                    Text(
                      user.phone,
                      style: monoStyle(context, size: 15, color: Theme.of(context).colorScheme.onSurface, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(color: open ? primary : palette.secondaryText, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            open
                                ? 'Connected · ${formatWindow(user.windowRemaining)} left'
                                : 'Paused · you\'ll reconnect before sending',
                            style: TextStyle(fontSize: 12, color: palette.secondaryText),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: enabled ? () => changeWhatsAppNumber(context) : null,
                child: const Text('Change'),
              ),
            ],
          ),
        );
      },
    );
  }
}
