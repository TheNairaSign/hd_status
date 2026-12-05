import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import 'post_flow_shared.dart';

/// Progress stages for uploading and delivering an HD post via WhatsApp.
enum SendStep { uploading, sending, processing, sent, delivered }

/// Shows live upload progress and the WhatsApp delivery checklist while a
/// single item or clip is being sent.
class SendingStepView extends StatelessWidget {
  const SendingStepView({
    super.key,
    required this.sendStep,
    required this.clipPrefix,
    required this.phone,
    required this.thumbPath,
    required this.isVideo,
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
  final int uploadSent;
  final int uploadTotal;
  final bool showPreparedStep;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final uploading = sendStep == SendStep.uploading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xl),
        const PostFlowTitle('Sending in HD'),
        const SizedBox(height: AppSpacing.xs),
        PostFlowBody(
          '${clipPrefix}Sending to your WhatsApp chat with HD Status'
          '${phone == null ? '' : ' on $phone'}.',
        ),
        const SizedBox(height: AppSpacing.xl),
        SendProgressCard(
          sendStep: sendStep,
          thumbPath: thumbPath,
          isVideo: isVideo,
          uploadSent: uploadSent,
          uploadTotal: uploadTotal,
        ),
        const SizedBox(height: AppSpacing.md),
        SendChecklistCard(sendStep: sendStep, showPrepared: showPreparedStep),
        const SizedBox(height: AppSpacing.md),
        Center(
          child: Text(
            'Files are deleted from our servers once WhatsApp has them.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: context.appPalette.secondaryText),
          ),
        ),
        const Spacer(),
        PostFlowBottomBar(
          children: [OutlineActionButton(label: uploading ? 'Cancel' : 'Close', onPressed: onCancel)],
        ),
      ],
    );
  }
}

/// Card showing media thumbnail, current send step label, byte progress, and
/// linear progress bar.
class SendProgressCard extends StatelessWidget {
  const SendProgressCard({
    super.key,
    required this.sendStep,
    required this.thumbPath,
    required this.isVideo,
    required this.uploadSent,
    required this.uploadTotal,
  });

  final SendStep sendStep;
  final String? thumbPath;
  final bool isVideo;
  final int uploadSent;
  final int uploadTotal;

  @override
  Widget build(BuildContext context) {
    final uploading = sendStep == SendStep.uploading;
    final pct = uploadTotal == 0 ? 0.0 : uploadSent / uploadTotal;
    final label = switch (sendStep) {
      SendStep.uploading => 'Uploading',
      SendStep.sending => 'Sending',
      SendStep.processing => 'Preparing your HD video…',
      SendStep.sent => 'Sent to your chat',
      SendStep.delivered => 'Delivered',
    };

    return HdCard(
      child: Column(
        children: [
          Row(
            children: [
              MediaThumb(path: thumbPath, size: 44, isVideo: isVideo),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      uploading
                          ? '${(uploadSent / 1e6).toStringAsFixed(1)} of ${(uploadTotal / 1e6).toStringAsFixed(1)} MB'
                          : sendStep == SendStep.processing
                              ? 'Can take a couple of minutes for a long clip'
                              : formatBytes(uploadTotal),
                      style: monoStyle(context, size: 12),
                    ),
                  ],
                ),
              ),
              if (uploading)
                Text('${(pct * 100).round()}%', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: uploading ? pct : null, minHeight: 6),
          ),
        ],
      ),
    );
  }
}

/// Card listing the sequential milestones of sending an HD post.
class SendChecklistCard extends StatelessWidget {
  const SendChecklistCard({
    super.key,
    required this.sendStep,
    required this.showPrepared,
  });

  final SendStep sendStep;
  final bool showPrepared;

  @override
  Widget build(BuildContext context) {
    final uploading = sendStep == SendStep.uploading;
    final step = sendStep.index;
    StepMark mark({required bool done, required bool active}) =>
        done ? StepMark.done : (active ? StepMark.active : StepMark.pending);

    final uploadedMark = mark(done: !uploading, active: uploading);
    final preparedMark = mark(
      done: step >= SendStep.sent.index,
      active: sendStep == SendStep.sending || sendStep == SendStep.processing,
    );
    final sentMark = mark(
      done: sendStep == SendStep.delivered,
      active: sendStep == SendStep.sent ||
          (!showPrepared && (sendStep == SendStep.sending || sendStep == SendStep.processing)),
    );
    final deliveredMark = mark(done: sendStep == SendStep.delivered, active: false);

    return HdCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      child: Column(
        children: [
          StepRow(label: 'Uploaded', state: uploadedMark),
          if (showPrepared) ...[
            Divider(height: 1, color: context.appPalette.border),
            StepRow(label: 'Prepared for WhatsApp', state: preparedMark),
          ],
          Divider(height: 1, color: context.appPalette.border),
          StepRow(label: 'Sent to your chat', state: sentMark),
          Divider(height: 1, color: context.appPalette.border),
          StepRow(label: 'Delivered', state: deliveredMark),
        ],
      ),
    );
  }
}
