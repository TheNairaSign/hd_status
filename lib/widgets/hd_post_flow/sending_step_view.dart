import 'package:flutter/material.dart';

import '../../brand.dart';
import '../hd_widgets.dart';
import 'post_timeline_view.dart';

/// Progress stages for uploading and delivering an HD post via WhatsApp.
enum SendStep { uploading, sending, processing, sent, delivered }

/// Sending phase: the post timeline with Upload, Send or In your chat
/// active, with live upload progress.
class SendingStepView extends StatelessWidget {
  const SendingStepView({
    super.key,
    required this.sendStep,
    required this.clipPrefix,
    required this.phone,
    required this.thumbPath,
    required this.isVideo,
    required this.duration,
    required this.uploadSent,
    required this.uploadTotal,
    required this.showPreparedStep,
    required this.onCancel,
  });

  final SendStep sendStep;
  final String clipPrefix;
  final String? phone;
  final String? thumbPath;
  final bool isVideo;
  final Duration duration;
  final int uploadSent;
  final int uploadTotal;

  /// The server re-encodes this video: "Send" mentions that step.
  final bool showPreparedStep;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final uploading = sendStep == SendStep.uploading;
    final pct = uploadTotal == 0 ? 0.0 : uploadSent / uploadTotal;
    final active = switch (sendStep) {
      SendStep.uploading => PostStage.upload,
      SendStep.sending || SendStep.processing => PostStage.send,
      SendStep.sent => PostStage.inChat,
      SendStep.delivered => PostStage.forward,
    };
    String mb(int b) => (b / 1e6).toStringAsFixed(1);

    return HdPostTimelineView(
      thumbPath: thumbPath,
      isVideo: isVideo,
      mediaLabel: postMediaLabel(clipPrefix: clipPrefix, isVideo: isVideo, duration: duration),
      destination: 'To your WhatsApp chat with $kChatName${phone == null ? '' : ' on $phone'}',
      headline: switch (active) {
        PostStage.inChat || PostStage.forward => 'Almost in your chat',
        _ => 'Sending it in HD',
      },
      active: active,
      activeProgress: uploading ? pct : null,
      notes: {
        ...pendingStageNotes,
        PostStage.prepare: 'Ready for WhatsApp',
        PostStage.upload: uploading ? '${mb(uploadSent)} of ${mb(uploadTotal)} MB · ${(pct * 100).round()}%' : 'Uploaded · ${formatBytes(uploadTotal)}',
        if (sendStep == SendStep.processing)
          PostStage.send: 'Preparing your HD video… can take a couple of minutes for a long clip'
        else if (sendStep == SendStep.sending)
          PostStage.send: showPreparedStep ? 'Preparing it for WhatsApp' : '$kChatName is sending it to you'
        else if (!uploading)
          PostStage.send: 'Sent',
        if (sendStep == SendStep.sent) PostStage.inChat: 'Waiting for WhatsApp to confirm',
        if (sendStep == SendStep.delivered) PostStage.inChat: 'Delivered',
      },
      actionLabel: uploading ? 'Cancel' : 'Close',
      onAction: onCancel,
      footnote: 'Files are deleted from our servers once WhatsApp has them.',
    );
  }
}
