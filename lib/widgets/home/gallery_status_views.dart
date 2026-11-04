import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';

/// Card shown when gallery permission is denied or not granted.
class GalleryPermissionCard extends StatelessWidget {
  const GalleryPermissionCard({
    super.key,
    required this.onAllowAccess,
    required this.onBrowseFiles,
    this.opening = false,
  });

  final VoidCallback onAllowAccess;
  final VoidCallback onBrowseFiles;
  final bool opening;

  @override
  Widget build(BuildContext context) {
    return HdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'See your photos and videos here',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Allow access to pick straight from your gallery, or browse your files instead.',
            style: TextStyle(fontSize: 13, color: context.appPalette.secondaryText),
          ),
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(label: 'Allow access', onPressed: onAllowAccess),
          const SizedBox(height: AppSpacing.sm),
          OutlineActionButton(label: 'Browse files', onPressed: opening ? null : onBrowseFiles),
        ],
      ),
    );
  }
}

/// Notice banner shown when gallery permission is limited on iOS/Android.
class GalleryLimitedBanner extends StatelessWidget {
  const GalleryLimitedBanner({super.key, required this.onManage});

  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Showing the photos and videos you allowed.',
            style: TextStyle(fontSize: 12, color: context.appPalette.secondaryText),
          ),
        ),
        TextButton(onPressed: onManage, child: const Text('Manage')),
      ],
    );
  }
}

/// Empty view when no media exists or no media matches filters.
class GalleryEmptyView extends StatelessWidget {
  const GalleryEmptyView({
    super.key,
    required this.filtersActive,
    required this.onClearFilters,
    required this.onBrowseFiles,
  });

  final bool filtersActive;
  final VoidCallback onClearFilters;
  final VoidCallback onBrowseFiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: AppSpacing.xl),
        Text(
          filtersActive ? 'Nothing matches these filters' : 'No photos or videos yet',
          style: TextStyle(color: context.appPalette.secondaryText),
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtersActive)
          OutlineActionButton(label: 'Clear filters', onPressed: onClearFilters)
        else
          OutlineActionButton(label: 'Browse files', onPressed: onBrowseFiles),
      ],
    );
  }
}
