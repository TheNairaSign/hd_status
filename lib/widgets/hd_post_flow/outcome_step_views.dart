import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Error step shown when preparing, uploading, or sending fails with an
/// option to retry.
class FailedStepView extends StatelessWidget {
  const FailedStepView({
    super.key,
    required this.multi,
    required this.clipNumber,
    required this.message,
    required this.sentCount,
    required this.totalCount,
    required this.onRetry,
    required this.onClose,
  });

  final bool multi;
  final int clipNumber;
  final String message;
  final int sentCount;
  final int totalCount;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return PostFlowStatusView(
      leading: Icon(Icons.error_outline_rounded, size: 44, color: Theme.of(context).colorScheme.error),
      title: multi ? "Clip $clipNumber didn't send" : "Your HD post didn't send",
      body: message,
      extra: sentCount > 0 ? Text('$sentCount of $totalCount sent so far', style: monoStyle(context)) : null,
      bottomActions: [
        PrimaryButton(label: 'Try again', onPressed: onRetry),
        const SizedBox(height: AppSpacing.sm),
        OutlineActionButton(label: 'Close', onPressed: onClose),
      ],
    );
  }
}

/// Terminal step shown when the user hits today's HD post quota limit.
class DailyLimitStepView extends StatelessWidget {
  const DailyLimitStepView({
    super.key,
    required this.isPro,
    required this.sentCount,
    required this.totalCount,
    required this.onGoPro,
    required this.onClose,
  });

  final bool isPro;
  final int sentCount;
  final int totalCount;
  final VoidCallback onGoPro;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return PostFlowStatusView(
      leading: Icon(Icons.hourglass_bottom_rounded, size: 44, color: context.appPalette.secondaryText),
      title: isPro ? "You've reached today's HD limit" : "You've used today's HD posts",
      body: 'HD posts reset at midnight. Come back then to send this one.',
      extra: sentCount > 0 ? Text('$sentCount of $totalCount sent before the limit', style: monoStyle(context)) : null,
      bottomActions: [
        if (!isPro) ...[
          PrimaryButton(label: 'Go Pro for more HD posts', onPressed: onGoPro),
          const SizedBox(height: AppSpacing.sm),
        ],
        OutlineActionButton(label: 'Close', onPressed: onClose),
      ],
    );
  }
}

/// Terminal step shown when server-side HD posting is unavailable in the
/// user's region.
class UnavailableStepView extends StatelessWidget {
  const UnavailableStepView({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return PostFlowStatusView(
      leading: Icon(Icons.public_off_rounded, size: 44, color: context.appPalette.secondaryText),
      title: "HD posting isn't available in your region yet",
      body: "Nothing was used up. We'll let you know in the app when HD posting reaches your region.",
      bottomActions: [
        PrimaryButton(label: 'Close', onPressed: onClose),
      ],
    );
  }
}
