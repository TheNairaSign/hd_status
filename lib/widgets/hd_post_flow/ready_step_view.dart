import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Final step showing instructions to forward the delivered HD media from the
/// WhatsApp chat to Status.
class ReadyStepView extends StatelessWidget {
  const ReadyStepView({
    super.key,
    required this.multi,
    required this.isVideo,
    required this.sentCount,
    required this.totalCount,
    required this.thumbPath,
    required this.onOpenChat,
    required this.onPostAnother,
    this.deliveryConfirmed = true,
  });

  final bool multi;
  final bool isVideo;
  final int sentCount;
  final int totalCount;
  final String? thumbPath;
  final VoidCallback onOpenChat;
  final VoidCallback onPostAnother;

  /// False while WhatsApp hasn't confirmed delivery yet: the copy then says
  /// the post is on its way instead of claiming it's already in the chat.
  final bool deliveryConfirmed;

  @override
  Widget build(BuildContext context) {
    final noun = isVideo || multi ? 'video' : 'photo';
    final where = deliveryConfirmed ? 'in your chat' : 'on the way to your chat';
    final body = multi
        ? 'Your ${sentCount == 1 ? 'clip is' : '$sentCount clips are'} $where with HD Status. '
            'Forward ${sentCount == 1 ? 'it' : 'them in order'} to post to Status.'
        : 'Your HD $noun is $where with HD Status. Forward it to post it to Status.';
    final note = deliveryConfirmed ? null : 'It usually arrives within a minute.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton.outlined(
            onPressed: onPostAnother,
            icon: const Icon(Icons.close, size: 18),
            style: IconButton.styleFrom(side: BorderSide(color: context.appPalette.border)),
          ),
        ),
        PostFlowTitle(deliveryConfirmed ? 'Ready in WhatsApp' : 'On its way to WhatsApp'),
        const SizedBox(height: AppSpacing.sm),
        PostFlowBody(body),
        if (note != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(note, style: monoStyle(context)),
        ],
        if (multi && sentCount < totalCount) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('$sentCount of $totalCount clips sent. Open this video again to send the rest.', style: monoStyle(context)),
        ],
        const SizedBox(height: AppSpacing.xl),
        const ReadyStepCard(stepNumber: 1, title: 'Open the HD Status chat', icon: Icons.chat_outlined),
        const SizedBox(height: AppSpacing.sm),
        ReadyStepCard(stepNumber: 2, title: 'Long-press the $noun', icon: Icons.touch_app_outlined, thumbPath: thumbPath),
        const SizedBox(height: AppSpacing.sm),
        const ReadyStepCard(stepNumber: 3, title: 'Forward → My status', icon: Icons.forward_outlined),
        const Spacer(),
        PostFlowBottomBar(
          children: [
            PrimaryButton(label: 'Open WhatsApp chat', onPressed: onOpenChat),
            const SizedBox(height: AppSpacing.sm),
            OutlineActionButton(label: 'Post another', onPressed: onPostAnother),
          ],
        ),
      ],
    );
  }
}

/// Numbered instruction card for one step of forwarding a delivered HD post
/// to WhatsApp Status.
class ReadyStepCard extends StatelessWidget {
  const ReadyStepCard({
    super.key,
    required this.stepNumber,
    required this.title,
    required this.icon,
    this.thumbPath,
  });

  final int stepNumber;
  final String title;
  final IconData icon;
  final String? thumbPath;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return HdCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: context.appPalette.border.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
            ),
            child: thumbPath != null
                ? Padding(padding: const EdgeInsets.all(10), child: MediaThumb(path: thumbPath, size: 44, radius: 6))
                : Icon(icon, color: primary),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow('Step $stepNumber', color: primary),
                const SizedBox(height: 2),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
