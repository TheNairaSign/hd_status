import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'home_hero.dart';

enum MediaFilter { all, photos, videos }

/// Gallery order. Only orders the system media store can apply across the
/// whole library (so paging stays correct) — no size or length sorting.
enum MediaSort { newest, oldest, recentlyEdited }

/// Video length relative to one Status clip.
enum MediaLength { any, fitsOneStatus, needsSplitting }

/// Filter chips and tool actions row above the media grid.
class HomeFilterBar extends StatelessWidget {
  const HomeFilterBar({
    super.key,
    required this.filter,
    required this.sort,
    required this.length,
    required this.albumId,
    required this.selecting,
    required this.opening,
    required this.onFilterSelected,
    required this.onSortPressed,
    required this.onFilterPressed,
    required this.onBrowseFiles,
    required this.onToggleSelect,
  });

  final MediaFilter filter;
  final MediaSort sort;
  final MediaLength length;
  final String? albumId;
  final bool selecting;
  final bool opening;
  final ValueChanged<MediaFilter> onFilterSelected;
  final VoidCallback onSortPressed;
  final VoidCallback onFilterPressed;
  final VoidCallback onBrowseFiles;
  final VoidCallback onToggleSelect;

  static String sortLabel(MediaSort s) => switch (s) {
        MediaSort.newest => 'Newest',
        MediaSort.oldest => 'Oldest',
        MediaSort.recentlyEdited => 'Edited',
      };

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;

    Widget tool(IconData icon, String label, VoidCallback onTap, {bool active = false}) {
      final color = active ? Theme.of(context).colorScheme.primary : onSurface;
      return TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18, color: color),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w800, color: color, fontSize: 13),
        ),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }

    final activeCount = (albumId != null ? 1 : 0) + (length != MediaLength.any ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (length == MediaLength.any) ...[
          SegmentedTabs<MediaFilter>(
            values: const [MediaFilter.all, MediaFilter.videos, MediaFilter.photos],
            selected: filter,
            label: (f) => switch (f) {
              MediaFilter.all => 'All',
              MediaFilter.videos => 'Videos',
              MediaFilter.photos => 'Photos',
            },
            onSelected: onFilterSelected,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(child: tool(Icons.swap_vert_rounded, sortLabel(sort), onSortPressed)),
                  Flexible(
                    child: tool(
                      Icons.tune_rounded,
                      activeCount == 0 ? 'Filter' : 'Filter · $activeCount',
                      onFilterPressed,
                      active: activeCount > 0,
                    ),
                  ),
                ],
              ),
            ),
            tool(Icons.folder_open_rounded, 'Browse files', opening ? () {} : onBrowseFiles),
            TextButton(
              onPressed: onToggleSelect,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(selecting ? 'Cancel' : 'Select', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ],
    );
  }
}
