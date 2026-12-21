import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../services/backend.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Displays the waiting/polling state (or timeout failure state) after opening
/// WhatsApp to send the connect message.
class WaitingStepView extends StatelessWidget {
  const WaitingStepView({
    super.key,
    required this.waitFailed,
    required this.polling,
    required this.secondsLeft,
    required this.lastPoll,
    required this.useDevRoutes,
    required this.onRetryConnect,
    required this.onOpenWhatsApp,
    required this.onCheckAgain,
  });

  final bool waitFailed;
  final bool polling;
  final int secondsLeft;
  final PollReport? lastPoll;
  final bool useDevRoutes;
  final VoidCallback onRetryConnect;
  final VoidCallback onOpenWhatsApp;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final (title, body) = waitFailed
        ? waitFailureCopy(lastPoll)
        : (
            'Waiting for your message…',
            "Press Send in WhatsApp, then come back here. We'll keep checking for up to 60 seconds.",
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (waitFailed)
                      Icon(Icons.error_outline_rounded, size: 40, color: context.appPalette.secondaryText)
                    else
                      const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
                    const SizedBox(height: AppSpacing.lg),
                    PostFlowTitle(title),
                    const SizedBox(height: AppSpacing.sm),
                    PostFlowBody(body),
                    const SizedBox(height: AppSpacing.lg),
                    if (!waitFailed)
                      HdCard(
                        color: context.appPalette.border.withValues(alpha: 0.3),
                        borderColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
                        child: Row(
                          children: [
                            Text(polling ? 'Checking' : 'Waiting for you to come back', style: monoStyle(context)),
                            const Spacer(),
                            if (polling)
                              Text('0:${secondsLeft.toString().padLeft(2, '0')} left', style: monoStyle(context)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        PostFlowBottomBar(
          children: [
            if (useDevRoutes && waitFailed) ...[
              PrimaryButton(label: 'Try again', onPressed: onRetryConnect),
              SecondaryButton(label: 'Check again', onPressed: onCheckAgain),
            ] else if (waitFailed) ...[
              PrimaryButton(label: 'Open WhatsApp again', onPressed: onOpenWhatsApp),
              SecondaryButton(label: 'Check again', onPressed: onCheckAgain),
            ] else
              OutlineActionButton(label: 'Open WhatsApp again', onPressed: onOpenWhatsApp),
          ],
        ),
      ],
    );
  }
}

/// Title + body for a connect check that timed out, chosen from what the
/// polling actually saw, so a server/network problem isn't reported as
/// "we didn't get your message".
(String, String) waitFailureCopy(PollReport? poll) {
  if (poll != null && poll.allFailed) {
    final e = poll.lastError;
    return (
      "We couldn't check with $kAppName",
      'Your message may have arrived, but every check failed'
          '${e != null ? ' (${e.code == 'NETWORK' ? 'no connection' : e.code})' : ''}. '
          'Check your connection, then tap Check again.',
    );
  }
  final session = poll?.lastSession;
  if (session != null && session.linked && !session.windowOpen) {
    return (
      'Your number is linked, but the chat is closed',
      "We haven't received a new message from you in the last 24 hours. "
          'Send any message to $kChatName in WhatsApp, then tap Check again.',
    );
  }
  return (
    "We didn't get your message",
    'Make sure you pressed Send in WhatsApp, then try again. Nothing has been used up.',
  );
}
