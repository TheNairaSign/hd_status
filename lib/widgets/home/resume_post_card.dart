import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Home card offering to finish a post the app stopped in the middle of.
class ResumePostCard extends StatelessWidget {
  const ResumePostCard({
    super.key,
    required this.itemsLeft,
    required this.busy,
    required this.onFinish,
    required this.onDiscard,
  });

  final int itemsLeft;
  final bool busy;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(
                child: Text('Finish your HD post?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            itemsLeft == 1
                ? 'The app closed before it was sent. Pick up where it stopped.'
                : 'The app closed with $itemsLeft items still to send. Pick up where it stopped.',
            style: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w500, color: palette.secondaryText),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onFinish,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouchTarget)),
                  child: Text(busy ? 'One moment…' : 'Finish sending'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              TextButton(
                onPressed: busy ? null : onDiscard,
                style: TextButton.styleFrom(foregroundColor: palette.secondaryText),
                child: const Text('Discard'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
