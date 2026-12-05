import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Prompt shown when today's free HD posts are used up and the user can watch
/// a rewarded ad or upgrade to Pro.
class UnlockStepView extends StatelessWidget {
  const UnlockStepView({
    super.key,
    required this.multi,
    required this.clipNumber,
    required this.sentCount,
    required this.totalCount,
    required this.canWatchAd,
    required this.onBack,
    required this.onWatchAd,
    required this.onGoPro,
    required this.onDismiss,
  });

  final bool multi;
  final int clipNumber;
  final int sentCount;
  final int totalCount;
  final bool canWatchAd;
  final VoidCallback onBack;
  final VoidCallback onWatchAd;
  final VoidCallback onGoPro;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return PostFlowStatusView(
      topBar: BackLink(onTap: onBack),
      topFlex: 2,
      bottomFlex: 3,
      leading: Icon(Icons.play_circle_outline_rounded, size: 44, color: Theme.of(context).colorScheme.primary),
      title: multi ? 'Unlock clip $clipNumber' : 'Unlock this HD post',
      body: "You've used today's free HD posts. Watch a short ad to unlock one more"
          "${multi ? ' for this clip' : ''}, or go Pro for more HD posts a day.",
      extraSpacing: AppSpacing.md,
      extra: sentCount > 0 ? Text('$sentCount of $totalCount sent so far', style: monoStyle(context)) : null,
      bottomActions: [
        if (canWatchAd) PrimaryButton(label: 'Watch ad', onPressed: onWatchAd),
        const SizedBox(height: AppSpacing.sm),
        OutlineActionButton(label: 'Go Pro for more HD posts', onPressed: onGoPro),
        SecondaryButton(label: sentCount == 0 ? 'Not now' : 'Stop here', onPressed: onDismiss),
      ],
    );
  }
}

/// Loading state shown immediately after the rewarded ad finishes while the
/// unlock is verified.
class UnlockingStepView extends StatelessWidget {
  const UnlockingStepView({super.key});

  @override
  Widget build(BuildContext context) {
    return const PostFlowStatusView(
      leading: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
      title: 'Unlocking your HD post…',
      body: 'This takes a few seconds after the ad ends.',
    );
  }
}

/// Shown when the rewarded ad completed but server-side reward confirmation
/// is still pending.
class RewardPendingStepView extends StatelessWidget {
  const RewardPendingStepView({
    super.key,
    required this.rechecking,
    required this.onRecheck,
    required this.onStop,
  });

  final bool rechecking;
  final VoidCallback onRecheck;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return PostFlowStatusView(
      leading: Icon(Icons.hourglass_top_rounded, size: 44, color: Theme.of(context).colorScheme.primary),
      title: 'Confirming your reward',
      body: "You watched the ad to the end. We're waiting for Google to confirm it, which usually takes a few "
          "seconds but can take longer. You won't need to watch another ad for this post.",
      bottomActions: [
        PrimaryButton(label: rechecking ? 'Checking…' : 'Check again', onPressed: rechecking ? null : onRecheck),
        SecondaryButton(label: 'Stop here', onPressed: onStop),
      ],
    );
  }
}
