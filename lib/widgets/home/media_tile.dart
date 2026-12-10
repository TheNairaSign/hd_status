import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../engine/constants.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';

/// Small badge overlay for media duration or status label (e.g. "Split").
class MediaBadge extends StatelessWidget {
  const MediaBadge({super.key, required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? const Color(0xB8121214),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color != null
              ? Theme.of(context).colorScheme.onPrimary
              : Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Grid tile displaying a photo or video thumbnail with selection indicators and duration.
class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.asset,
    required this.thumb,
    required this.selecting,
    required this.selectedOrder,
    required this.onTap,
    required this.onLongPress,
    this.radius = 16,
  });

  final double radius;
  final AssetEntity asset;
  final Future<Uint8List?> thumb;
  final bool selecting;
  final int? selectedOrder;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isVideo = asset.type == AssetType.video;
    final long = isVideo && asset.duration > kSegmentSeconds;
    final selected = selectedOrder != null;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<Uint8List?>(
              future: thumb,
              builder: (context, snap) {
                final bytes = snap.data;
                if (bytes == null) {
                  return Container(color: context.appPalette.media);
                }
                return Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                );
              },
            ),
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: primary, width: 3),
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
            if (isVideo)
              Positioned(
                left: 6,
                bottom: 6,
                child: MediaBadge(text: formatClock(asset.videoDuration)),
              ),
            if (long && !selecting)
              Positioned(
                right: 6,
                top: 6,
                child: MediaBadge(text: 'Split', color: primary),
              ),
            if (selecting)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? primary
                        : Colors.black.withValues(alpha: 0.15),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: selected
                      ? Center(
                          child: Text(
                            '$selectedOrder',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          ),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
