import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_models.dart';
import '../engine/constants.dart';
import '../engine/segment_planner.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../models/media_info.dart';
import '../models/segment_plan.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/linked_number.dart';
import '../widgets/primary_button.dart';
import 'hd_post_flow_screen.dart';
import 'manual_split_screen.dart';

/// Long video (HD): splits into Status-length clips, each prepared to fit
/// the Cloud API limit and sent as its own HD message. Shows what the run
/// will cost in HD posts before anything is encoded.
class LongVideoHdScreen extends StatefulWidget {
  const LongVideoHdScreen({super.key, required this.info});

  final MediaInfo info;

  @override
  State<LongVideoHdScreen> createState() => _LongVideoHdScreenState();
}

class _LongVideoHdScreenState extends State<LongVideoHdScreen> {
  final _backend = HdBackend.instance;
  late final List<SegmentPlan> _segments;

  @override
  void initState() {
    super.initState();
    _segments = SegmentPlanner().plan(widget.info.duration ?? Duration.zero);
    _backend.addListener(_onBackend);
    if (_backend.linked) {
      _backend.refreshQuota().then((_) {}, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _backend.removeListener(_onBackend);
    super.dispose();
  }

  void _onBackend() {
    if (mounted) setState(() {});
  }

  List<HdPostSource> _sources(int count) => [
        for (final s in _segments.take(count))
          HdPostSource(info: widget.info, start: s.start, end: s.end, clipNumber: s.index + 1),
      ];

  void _send(int count) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: _sources(count))),
    );
  }

  Future<void> _goPro() async {
    try {
      final pro = await HdGate.paywall(context);
      if (pro && mounted) setState(() {});
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final textTheme = Theme.of(context).textTheme;
    final palette = context.appPalette;
    final target = hdTargetBytes(_backend.config!.videoLimit);
    final total = _segments.length;
    final perSecond = (info.duration?.inSeconds ?? 0) > 0 ? info.sizeBytes ~/ info.duration!.inSeconds : null;

    final q = _backend.linked ? _backend.quota : null;
    // Free users can keep going past the allowance with one ad per clip, so
    // only the posts available *without* an ad decide the default button.
    final available = q?.postsAvailable;
    final canAll = q == null || (available ?? 0) >= total || q.isPro;
    final sendNow = q == null ? total : (canAll ? total : (available ?? 0));

    final dims = info.dimensionsLabel;
    final meta = [
      if (dims.isNotEmpty) _resolutionLabel(info),
      formatBytes(info.sizeBytes),
    ].join(' · ');

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding - 4, vertical: AppSpacing.xs),
              child: BackLink(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
                children: [
                  Row(
                    children: [
                      MediaThumb(path: info.thumbnailPath, size: 100, isVideo: true, radius: 14),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Eyebrow('Long video', color: Theme.of(context).colorScheme.primary),
                            const SizedBox(height: 2),
                            Text(info.durationLabel,
                                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                            Text(meta, style: monoStyle(context, size: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Status clips are up to ${formatClock(const Duration(seconds: kSegmentSeconds))}. '
                    "We'll split this into $total clips, each under ${(target / 1000000).round()} MB, "
                    'and send each one as its own HD message.',
                    style: TextStyle(fontSize: 14, height: 1.45, color: palette.secondaryText),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  HdCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final s in _segments) ...[
                          if (s.index > 0) Divider(height: 1, color: palette.border),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 11),
                            child: Row(
                              children: [
                                Text((s.index + 1).toString().padLeft(2, '0'),
                                    style: monoStyle(context,
                                        color: Theme.of(context).colorScheme.onSurface, weight: FontWeight.w700)),
                                const SizedBox(width: AppSpacing.md),
                                Text('${formatClock(s.start)}–${formatClock(s.end)}', style: monoStyle(context)),
                                const Spacer(),
                                Text(
                                  '~${formatBytes(HdVideoPlan.estimateBytes(s.duration, target, sourceBytesPerSecond: perSecond))}',
                                  style: monoStyle(context),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const LinkedNumberCard(),
                  if (_backend.linked) const SizedBox(height: AppSpacing.md),
                  if (q != null && !canAll)
                    WarnCard(
                      title: 'This will use $total HD posts (you have ${available ?? 0})',
                      body: q.adsEnabled
                          ? 'Send ${available ?? 0} now, then watch an ad for each extra clip, or go Pro for more HD posts a day.'
                          : 'Send ${available ?? 0} now, or go Pro for more HD posts a day.',
                    )
                  else if (q == null && !_backend.linked)
                    WarnCard(
                      title: 'This will use $total HD posts',
                      body: "You'll connect WhatsApp once, then we'll check how many HD posts you have today.",
                    ),
                  const SizedBox(height: AppSpacing.xl),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenPadding, AppSpacing.sm, AppSpacing.screenPadding, AppSpacing.sm),
              child: Column(
                children: [
                  if (canAll)
                    PrimaryButton(label: 'Send all $total clips', onPressed: () => _send(total))
                  else if (sendNow > 0)
                    PrimaryButton(
                      label: 'Send $sendNow ${sendNow == 1 ? 'clip' : 'clips'} now',
                      // The flow keeps going past the allowance with an ad
                      // per clip, so hand it every clip, not just sendNow.
                      onPressed: () => _send(total),
                    )
                  else
                    PrimaryButton(
                      label: q.next == QuotaNext.watchAd ? 'Watch an ad to send clip 1' : 'Go Pro to send these clips',
                      onPressed: q.next == QuotaNext.watchAd ? () => _send(total) : _goPro,
                    ),
                  if (q != null && !q.isPro && !canAll) ...[
                    const SizedBox(height: AppSpacing.sm),
                    OutlineActionButton(label: 'Go Pro for more HD posts a day', onPressed: _goPro),
                  ],
                  SecondaryButton(
                    label: 'Choose a clip manually',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ManualSplitScreen(mediaInfo: info)),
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

  String _resolutionLabel(MediaInfo info) {
    final w = info.width ?? 0;
    final h = info.height ?? 0;
    final short = w < h ? w : h;
    if (short >= 2160) return '4K';
    if (short >= 1440) return '1440p';
    if (short >= 1080) return '1080p';
    if (short >= 720) return '720p';
    return info.dimensionsLabel;
  }
}
