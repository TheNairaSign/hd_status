import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';

/// Bottom bar shown when multi-selecting assets in HomeScreen.
class HomeSelectionBar extends StatelessWidget {
  const HomeSelectionBar({
    super.key,
    required this.selectedCount,
    required this.videoCount,
    required this.opening,
    required this.onNext,
  });

  final int selectedCount;
  final int videoCount;
  final bool opening;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final photoCount = selectedCount - videoCount;
    final summary = selectedCount == 0
        ? 'Tap items to select them'
        : '$selectedCount selected · $photoCount ${photoCount == 1 ? 'photo' : 'photos'} · $videoCount ${videoCount == 1 ? 'video' : 'videos'}';

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.md, AppSpacing.screenPadding, AppSpacing.sm),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(top: BorderSide(color: context.appPalette.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(summary, style: monoStyle(context)),
            const SizedBox(height: AppSpacing.sm),
            PrimaryButton(
              label: opening ? 'Preparing…' : 'Next',
              onPressed: selectedCount == 0 || opening ? null : onNext,
            ),
          ],
        ),
      ),
    );
  }
}
