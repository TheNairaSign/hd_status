import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'post_flow_shared.dart';

/// Final step: the media is in (or on its way to) the user's WhatsApp chat.
/// A three-card guide, swiped or stepped with arrows, shows how to forward
/// it to Status.
class ReadyStepView extends StatefulWidget {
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
  State<ReadyStepView> createState() => _ReadyStepViewState();
}

class _ReadyStepViewState extends State<ReadyStepView> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    _pages.animateToPage(page, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final palette = context.appPalette;
    final noun = w.isVideo || w.multi ? 'video' : 'photo';
    final where = w.deliveryConfirmed ? 'in your chat' : 'on the way to your chat';
    final body = w.multi
        ? 'Your ${w.sentCount == 1 ? 'clip is' : '${w.sentCount} clips are'} $where with $kChatName. '
            'Forward ${w.sentCount == 1 ? 'it' : 'them in order'} to post to Status.'
        : 'Your HD $noun is $where with $kChatName. Forward it to post it to Status.';

    final cards = [
      (title: 'Open the $kChatName chat', body: 'Your $noun is the newest message from $kChatName.'),
      (title: 'Long-press the $noun', body: 'Press and hold it, then tap the forward arrow.'),
      (title: 'Choose My status', body: 'Pick My status in the list and send.'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            _DeliveryPill(confirmed: w.deliveryConfirmed),
            const Spacer(),
            SquareIconButton(icon: Icons.close_rounded, tooltip: 'Close', onPressed: w.onPostAnother),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        DisplayHeadline(w.deliveryConfirmed ? 'Now, to your Status' : 'On its way to WhatsApp'),
        const SizedBox(height: AppSpacing.sm),
        PostFlowBody(body),
        if (!w.deliveryConfirmed) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('It usually arrives within a minute.', style: monoStyle(context)),
        ],
        if (w.multi && w.sentCount < w.totalCount) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('${w.sentCount} of ${w.totalCount} clips sent. Open this video again to send the rest.',
              style: monoStyle(context)),
        ],
        const SizedBox(height: AppSpacing.xl),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: cards.length,
            onPageChanged: (p) => setState(() => _page = p),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: _GuideCard(
                number: i + 1,
                title: cards[i].title,
                body: cards[i].body,
                thumbPath: i == 1 ? w.thumbPath : null,
                isVideo: w.isVideo,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            for (var i = 0; i < cards.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.only(right: 6),
                width: i == _page ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _page ? palette.ink : palette.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            const Spacer(),
            SquareIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Previous step',
              onPressed: _page == 0 ? null : () => _go(_page - 1),
            ),
            const SizedBox(width: AppSpacing.sm),
            SquareIconButton(
              icon: Icons.arrow_forward_rounded,
              tooltip: 'Next step',
              onPressed: _page == cards.length - 1 ? null : () => _go(_page + 1),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        PostFlowBottomBar(
          children: [
            PrimaryButton(label: 'Open WhatsApp chat', onPressed: w.onOpenChat),
            const SizedBox(height: AppSpacing.sm),
            OutlineActionButton(label: 'Post another', onPressed: w.onPostAnother),
          ],
        ),
      ],
    );
  }
}

class _DeliveryPill extends StatelessWidget {
  const _DeliveryPill({required this.confirmed});

  final bool confirmed;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final fg = confirmed ? palette.success : palette.secondaryText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: confirmed ? palette.successSoft : Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: confirmed ? null : Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(confirmed ? Icons.check_rounded : Icons.schedule_rounded, size: 15, color: fg),
          const SizedBox(width: 6),
          Text(confirmed ? 'In your chat' : 'On its way',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg)),
        ],
      ),
    );
  }
}

/// One numbered card of the forward-to-Status guide.
class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.number,
    required this.title,
    required this.body,
    required this.thumbPath,
    required this.isVideo,
  });

  final int number;
  final String title;
  final String body;
  final String? thumbPath;
  final bool isVideo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: context.appPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$number',
                style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      fontSize: 72,
                      height: 0.9,
                      color: scheme.primary,
                    ),
              ),
              const Spacer(),
              if (thumbPath != null) MediaThumb(path: thumbPath, size: 64, isVideo: isVideo, radius: 16),
            ],
          ),
          const Spacer(),
          Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 26)),
          const SizedBox(height: AppSpacing.sm),
          Text(body, style: TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: context.appPalette.secondaryText)),
        ],
      ),
    );
  }
}
