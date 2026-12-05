import 'package:flutter/material.dart';

import '../../hd/hd_media.dart';
import '../hd_widgets.dart';

/// Preparing step wrapper around [PreparingView] that derives the encoding
/// labels and progress fraction from the active [PrepareStage].
class PreparingStepView extends StatelessWidget {
  const PreparingStepView({
    super.key,
    required this.thumbPath,
    required this.isVideo,
    required this.asIs,
    required this.limitMb,
    required this.clipPrefix,
    required this.stage,
    required this.prepareProgress,
    required this.onCancel,
  });

  final String? thumbPath;
  final bool isVideo;
  final bool asIs;
  final int limitMb;
  final String clipPrefix;
  final PrepareStage stage;
  final double prepareProgress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final encodeLabel = asIs
        ? 'Checking your video'
        : isVideo
            ? 'Encoding H.264 to fit $limitMb MB'
            : 'Preparing a JPEG under $limitMb MB';

    return PreparingView(
      thumbPath: thumbPath,
      isVideo: isVideo,
      title: '$clipPrefix$encodeLabel',
      subtitle: asIs
          ? 'Uploading as it is · no re-encode'
          : isVideo
              ? 'For WhatsApp · H.264 · up to $limitMb MB'
              : 'For WhatsApp · JPEG · up to $limitMb MB',
      steps: [isVideo ? 'Reading video' : 'Reading photo', encodeLabel, 'Checking the file'],
      stageIndex: stage.index,
      progress: switch (stage) {
        PrepareStage.reading => 0.05,
        PrepareStage.encoding => 0.05 + prepareProgress * 0.85,
        PrepareStage.checking => 0.95,
      },
      onCancel: onCancel,
    );
  }
}
