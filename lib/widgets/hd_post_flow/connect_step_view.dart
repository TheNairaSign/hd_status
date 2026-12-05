import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../connect_preview.dart';
import '../dev_connect.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Prompts the user to send a WhatsApp message to link or reconnect their
/// 24-hour messaging window before sending an HD post.
class ConnectStepView extends StatelessWidget {
  const ConnectStepView({
    super.key,
    required this.reconnecting,
    required this.message,
    required this.ready,
    required this.useDevRoutes,
    required this.onBack,
    required this.onOpenWhatsApp,
    required this.onDevConnect,
  });

  final bool reconnecting;
  final String message;
  final bool ready;
  final bool useDevRoutes;
  final VoidCallback onBack;
  final VoidCallback onOpenWhatsApp;
  final Future<void> Function(String phone) onDevConnect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BackLink(onTap: onBack),
        Expanded(
          child: ListView(
            children: [
              const SizedBox(height: AppSpacing.xl),
              PostFlowTitle(reconnecting ? 'Reconnect your WhatsApp' : 'Connect your WhatsApp'),
              const SizedBox(height: AppSpacing.sm),
              PostFlowBody(
                reconnecting
                    ? 'Send us one message to keep posting in HD.'
                    : 'Send us one message so HD posts can reach your WhatsApp.',
              ),
              const SizedBox(height: AppSpacing.xl),
              ConnectMessagePreview(
                message: message,
                // In dev builds the number field below is needed first.
                onTap: useDevRoutes || !ready ? null : onOpenWhatsApp,
              ),
            ],
          ),
        ),
        if (useDevRoutes)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
            child: DevConnectPanel(label: 'Open WhatsApp and send', onConnect: onDevConnect),
          )
        else
          PostFlowBottomBar(
            children: [
              PrimaryButton(label: 'Open WhatsApp and send', onPressed: ready ? onOpenWhatsApp : null),
            ],
          ),
      ],
    );
  }
}
