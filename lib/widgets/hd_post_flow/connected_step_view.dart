import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Card summarizing the linked WhatsApp phone number and remaining 24-hour
/// messaging window.
class ConnectedWhatsAppCard extends StatelessWidget {
  const ConnectedWhatsAppCard({
    super.key,
    required this.phone,
    required this.windowRemaining,
  });

  final String phone;
  final Duration windowRemaining;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return HdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('Connected WhatsApp'),
          const SizedBox(height: AppSpacing.sm),
          Text(
            phone,
            style: monoStyle(
              context,
              size: 19,
              color: Theme.of(context).colorScheme.onSurface,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: primary, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(
                'Connected · ${formatWindow(windowRemaining)} left',
                style: TextStyle(fontSize: 13, color: context.appPalette.secondaryText),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Confirmation step shown after a user's first WhatsApp link succeeds.
class ConnectedStepView extends StatelessWidget {
  const ConnectedStepView({
    super.key,
    required this.phone,
    required this.windowRemaining,
    required this.multi,
    required this.onContinue,
  });

  final String phone;
  final Duration windowRemaining;
  final bool multi;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return PostFlowStatusView(
      leading: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
        child: Icon(Icons.check_rounded, color: primary),
      ),
      title: 'WhatsApp connected',
      body: "WhatsApp only lets us send to you for 24 hours after your last message. We'll remind you before it runs out.",
      extraSpacing: AppSpacing.xl,
      extra: ConnectedWhatsAppCard(phone: phone, windowRemaining: windowRemaining),
      bottomActions: [
        PrimaryButton(label: multi ? 'Send my HD clips' : 'Send my HD post', onPressed: onContinue),
      ],
    );
  }
}
