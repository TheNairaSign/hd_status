import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../hd/hd_media.dart';
import 'post_timeline_view.dart';

/// Preparing phase: the post timeline with "Prepare" active, its note and
/// progress derived from the active [PrepareStage].
class PreparingStepView extends StatelessWidget {
  const PreparingStepView({
    super.key,
    required this.thumbPath,
    required this.isVideo,
    required this.asIs,
    required this.limitMb,
    required this.clipPrefix,
    required this.duration,
    required this.stage,
    required this.prepareProgress,
    required this.onCancel,
    this.shrinking = false,
  });

  /// Re-encoding because the first pass came out over the size limit.
  final bool shrinking;

  final String? thumbPath;
  final bool isVideo;
  final bool asIs;
  final int limitMb;
  final String clipPrefix;
  final Duration duration;
  final PrepareStage stage;
  final double prepareProgress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final encodeLabel = asIs
        ? 'Checking your video · uploading as it is'
        : isVideo
            ? 'Encoding H.264 to fit $limitMb MB'
            : 'Preparing a JPEG under $limitMb MB';
    final note = switch (stage) {
      PrepareStage.reading => isVideo ? 'Reading video' : 'Reading photo',
      PrepareStage.encoding => shrinking ? 'Making it smaller to fit $limitMb MB' : encodeLabel,
      PrepareStage.checking => 'Checking the file',
    };

    return HdPostTimelineView(
      thumbPath: thumbPath,
      isVideo: isVideo,
      mediaLabel: postMediaLabel(clipPrefix: clipPrefix, isVideo: isVideo, duration: duration),
      destination: 'To your WhatsApp chat with $kChatName',
      headline: 'Getting it ready',
      active: PostStage.prepare,
      activeProgress: switch (stage) {
        PrepareStage.reading => 0.05,
        PrepareStage.encoding => 0.05 + prepareProgress * 0.85,
        PrepareStage.checking => 0.95,
      },
      notes: {...pendingStageNotes, PostStage.prepare: note},
      actionLabel: 'Cancel',
      onAction: onCancel,
    );
  }
}
