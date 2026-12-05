import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The pre-filled WhatsApp message, as one tappable row: tapping it does the
/// same as the screen's main button (opens WhatsApp with it typed).
class ConnectMessagePreview extends StatelessWidget {
  const ConnectMessagePreview({super.key, required this.message, required this.onTap});

  final String message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: palette.border.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: message.isEmpty
                    ? const LinearProgressIndicator(minHeight: 2)
                    : Text(message, style: const TextStyle(fontSize: 14)),
              ),
              const SizedBox(width: AppSpacing.sm),
              CircleAvatar(
                radius: 18,
                backgroundColor: primary,
                child: Icon(Icons.send_rounded, size: 18, color: Theme.of(context).colorScheme.onPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
