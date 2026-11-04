import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../engine/constants.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import '../primary_button.dart';
import 'home_filter_bar.dart';

/// Bottom sheet for selecting gallery sort order.
class SortBottomSheet extends StatelessWidget {
  const SortBottomSheet({super.key, required this.currentSort});

  final MediaSort currentSort;

  static Future<MediaSort?> show(BuildContext context, MediaSort currentSort) {
    return showModalBottomSheet<MediaSort>(
      context: context,
      builder: (ctx) => SortBottomSheet(currentSort: currentSort),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.lg, AppSpacing.screenPadding, AppSpacing.sm),
            child: Eyebrow('Sort by'),
          ),
          for (final s in MediaSort.values)
            ListTile(
              title: Text(switch (s) {
                MediaSort.newest => 'Newest first',
                MediaSort.oldest => 'Oldest first',
                MediaSort.recentlyEdited => 'Recently edited',
              }),
              trailing: s == currentSort ? Icon(Icons.check_rounded, color: Theme.of(context).colorScheme.primary) : null,
              onTap: () => Navigator.pop(context, s),
            ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

/// The result returned when a user applies filters from [FilterBottomSheet].
class FilterResult {
  const FilterResult({required this.length, required this.albumId});
  final MediaLength length;
  final String? albumId;
}

/// Bottom sheet for filtering gallery by video length and album.
class FilterBottomSheet extends StatefulWidget {
  const FilterBottomSheet({
    super.key,
    required this.initialLength,
    required this.initialAlbumId,
    required this.albums,
  });

  final MediaLength initialLength;
  final String? initialAlbumId;
  final List<AssetPathEntity> albums;

  static Future<FilterResult?> show(
    BuildContext context, {
    required MediaLength currentLength,
    required String? currentAlbumId,
    required List<AssetPathEntity> albums,
  }) {
    return showModalBottomSheet<FilterResult>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => FilterBottomSheet(
        initialLength: currentLength,
        initialAlbumId: currentAlbumId,
        albums: albums,
      ),
    );
  }

  @override
  State<FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<FilterBottomSheet> {
  late MediaLength _length;
  late String? _albumId;

  @override
  void initState() {
    super.initState();
    _length = widget.initialLength;
    _albumId = widget.initialAlbumId;
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    Widget option(String title, bool selected, VoidCallback onTap, {String? subtitle}) => ListTile(
          dense: true,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: selected ? Icon(Icons.check_rounded, color: primary) : null,
          onTap: onTap,
        );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (ctx, controller) => SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: controller,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.lg, AppSpacing.screenPadding, AppSpacing.xs),
                    child: Eyebrow('Video length'),
                  ),
                  option('Any length', _length == MediaLength.any, () => setState(() => _length = MediaLength.any)),
                  option(
                    'Fits one Status',
                    _length == MediaLength.fitsOneStatus,
                    () => setState(() => _length = MediaLength.fitsOneStatus),
                    subtitle: 'Up to ${formatClock(const Duration(seconds: kSegmentSeconds))}',
                  ),
                  option(
                    'Long videos',
                    _length == MediaLength.needsSplitting,
                    () => setState(() => _length = MediaLength.needsSplitting),
                    subtitle: 'Over ${formatClock(const Duration(seconds: kSegmentSeconds))}, split into Status clips',
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.lg, AppSpacing.screenPadding, AppSpacing.xs),
                    child: Eyebrow('Album'),
                  ),
                  option('All albums', _albumId == null, () => setState(() => _albumId = null)),
                  for (final a in widget.albums)
                    option(a.name, _albumId == a.id, () => setState(() => _albumId = a.id)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.sm, AppSpacing.screenPadding, AppSpacing.sm),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _albumId = null;
                      _length = MediaLength.any;
                    }),
                    child: const Text('Reset'),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: PrimaryButton(
                      label: 'Show results',
                      onPressed: () => Navigator.pop(
                        context,
                        FilterResult(length: _length, albumId: _albumId),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
