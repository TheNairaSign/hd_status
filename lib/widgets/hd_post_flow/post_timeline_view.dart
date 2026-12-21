import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';
import 'post_flow_shared.dart';

/// Stage order of an HD post, shown as one timeline from the moment the
/// user taps "Send in HD" until the media is in their WhatsApp chat.
enum PostStage { prepare, upload, send, inChat, forward }

/// The single "sending" screen of the HD post flow. The Preparing and
/// Sending phases both render this with a different [active] stage, so the
/// user sees one screen whose steps light up in turn.
class HdPostTimelineView extends StatelessWidget {
  const HdPostTimelineView({
    super.key,
    required this.thumbPath,
    required this.isVideo,
    required this.mediaLabel,
    required this.destination,
    required this.headline,
    required this.active,
    required this.activeProgress,
    required this.notes,
    required this.actionLabel,
    required this.onAction,
    this.footnote,
  });

  final String? thumbPath;
  final bool isVideo;

  /// "Video · 0:24", "Photo", "Clip 2 of 3 · Video · 0:30".
  final String mediaLabel;

  /// "To your WhatsApp chat with HD Status".
  final String destination;
  final String headline;
  final PostStage active;

  /// 0..1 for the active stage, or null for indeterminate.
  final double? activeProgress;

  /// One line under each stage title, in [PostStage] order.
  final Map<PostStage, String> notes;
  final String actionLabel;
  final VoidCallback onAction;
  final String? footnote;

  static const _titles = {
    PostStage.prepare: 'Prepare',
    PostStage.upload: 'Upload',
    PostStage.send: 'Send',
    PostStage.inChat: 'In your chat',
    PostStage.forward: 'Forward to Status',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        TimelineMediaHeader(thumbPath: thumbPath, isVideo: isVideo, label: mediaLabel, detail: destination),
        const SizedBox(height: 28),
        DisplayHeadline(headline),
        const SizedBox(height: 28),
        Expanded(
          child: SingleChildScrollView(
            child: HdTimeline(
              stages: [
                for (final stage in PostStage.values) TimelineStage(_titles[stage]!, notes[stage] ?? ''),
              ],
              activeIndex: active.index,
              activeProgress: activeProgress,
              showActiveProgress: active != PostStage.inChat,
            ),
          ),
        ),
        if (footnote != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: Text(
                footnote!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: context.appPalette.secondaryText),
              ),
            ),
          ),
        PostFlowBottomBar(children: [OutlineActionButton(label: actionLabel, onPressed: onAction)]),
      ],
    );
  }
}

/// Notes shared by both phases for the stages after the active one.
const pendingStageNotes = {
  PostStage.upload: 'To $kAppName',
  PostStage.send: '$kChatName sends it to your chat',
  PostStage.inChat: 'From the $kChatName number',
  PostStage.forward: 'Your turn: one forward from the chat',
};

String postMediaLabel({required String clipPrefix, required bool isVideo, required Duration duration}) =>
    '$clipPrefix${isVideo ? 'Video · ${formatClock(duration)}' : 'Photo'}';
