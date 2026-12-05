import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_models.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../hd/hd_prefetch.dart';
import '../services/backend.dart';
import '../services/rewarded_ad_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';
import '../widgets/video_preview.dart';
import 'hd_post_flow_screen.dart';

/// Post confirm: preview, today's HD allowance, optional caption, then
/// "Post in HD". Gates on the server quota (spec §4.1 `next`) before any
/// encoding starts, so a user who needs an ad or Pro finds out up front.
class PostConfirmScreen extends StatefulWidget {
  const PostConfirmScreen({super.key, required this.source});

  final HdPostSource source;

  @override
  State<PostConfirmScreen> createState() => _PostConfirmScreenState();
}

class _PostConfirmScreenState extends State<PostConfirmScreen> with WidgetsBindingObserver {
  final _backend = HdBackend.instance;
  final _caption = TextEditingController();
  bool _busy = false;

  /// An ad was watched to the end but the server hasn't confirmed the
  /// reward yet. While set, the button rechecks instead of offering
  /// another ad for the same post.
  bool _rewardPending = false;

  /// Prepares (and, when connected, uploads) the post while the user is
  /// still here, so "Post in HD" mostly just sends.
  late final HdPrefetch _prefetch = HdPrefetch(widget.source);
  bool _handedToFlow = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backend.addListener(_onBackend);
    _prefetch.addListener(_onBackend);
    if (_backend.config != null) unawaited(_prefetch.start());
    if (_backend.linked) {
      _backend.refreshQuota().then((q) {
        // An ad will be needed: load it now so it plays straight away.
        if (q.next == QuotaNext.watchAd && !HdGate.isProAccount(q)) RewardedAdService.instance.preload();
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _backend.removeListener(_onBackend);
    _prefetch.removeListener(_onBackend);
    // Left without posting: stop the background work and drop its file.
    if (!_handedToFlow) _prefetch.cancel();
    _caption.dispose();
    super.dispose();
  }

  /// One quiet line about the background work, under the media details.
  String? get _prefetchStatus => switch (_prefetch.state) {
        PrefetchState.preparing => 'Getting it ready in the background… ${(_prefetch.progress * 100).round()}%',
        PrefetchState.uploading => _prefetch.uploadTotal == 0
            ? 'Uploading in the background…'
            : 'Uploading in the background… ${(_prefetch.uploadSent * 100 / _prefetch.uploadTotal).round()}%',
        PrefetchState.ready => _prefetch.objectKey != null ? 'Uploaded · ready to send' : 'Ready to send',
        _ => null,
      };

  void _onBackend() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _rewardPending && !_busy) _recheckReward(quiet: true);
  }

  /// Returns true when the reward is now confirmed.
  Future<bool> _recheckReward({bool quiet = false}) async {
    final result = await HdGate.recheckReward();
    if (!mounted) return false;
    if (result == AdUnlock.unlocked) {
      setState(() => _rewardPending = false);
      return true;
    }
    if (!quiet) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Still waiting for Google to confirm your reward. Try again in a moment.')),
      );
    }
    return false;
  }

  Future<void> _post() async {
    setState(() => _busy = true);
    try {
      // Decide on a fresh quota, never the cached one: it can predate an
      // upgrade or a promoter/admin grant and wrongly ask a Pro user to
      // watch an ad.
      Quota? quota;
      if (_backend.linked) {
        try {
          quota = await HdGate.freshQuota();
        } on ApiException {
          quota = _backend.quota;
        }
      }
      if (!mounted) return;
      if (_rewardPending) {
        if (!await _recheckReward()) return;
      } else {
        switch (quota?.next) {
          case QuotaNext.watchAd when HdGate.isProAccount(quota!):
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(HdGate.proAdMessage)));
            return;
          case QuotaNext.watchAd:
            final result = await HdGate.unlockWithAd();
            if (!mounted) return;
            if (result == AdUnlock.pending) {
              setState(() => _rewardPending = true);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Ad finished. We're confirming your reward; tap Check reward in a moment."),
                ),
              );
              return;
            }
            if (result != AdUnlock.unlocked) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(HdGate.adProblemMessage(result))));
              return;
            }
          case QuotaNext.upgrade:
            final pro = await HdGate.paywall(context);
            if (!mounted || !pro) return;
          case QuotaNext.limitReached:
          case QuotaNext.unavailable:
            return;
          default:
            break;
        }
      }
      if (!mounted) return;
      final caption = _caption.text.trim();
      _handedToFlow = true; // the flow adopts or cancels it from here
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HdPostFlowScreen(
            sources: [widget.source.withCaption(caption.isEmpty ? null : caption)],
            prefetch: _prefetch,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _buttonLabel(Quota? q) => _rewardPending
      ? 'Check reward'
      : switch (q?.next) {
          QuotaNext.watchAd when !HdGate.isProAccount(q!) => 'Watch an ad to post',
          QuotaNext.upgrade => 'Go Pro for more HD posts',
          QuotaNext.limitReached => 'Come back tomorrow',
          QuotaNext.unavailable => 'HD unavailable',
          _ => 'Post in HD',
        };

  @override
  Widget build(BuildContext context) {
    final info = widget.source.info;
    final textTheme = Theme.of(context).textTheme;
    final quota = _backend.linked ? _backend.quota : null;
    final blocked = quota?.next == QuotaNext.limitReached || quota?.next == QuotaNext.unavailable;

    final source = widget.source;
    final isClip = source.start != null && source.end != null;
    final meta = [
      if (isClip)
        'Clip ${formatClock(source.start!)}–${formatClock(source.end!)}'
      else
        (source.isVideo ? 'Video' : 'Photo'),
      if (source.isVideo) formatClock(source.duration),
      if (!isClip) formatBytes(info.sizeBytes),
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
                  if (source.isVideo)
                    // Taller than the photo frame: most Status videos are
                    // portrait, and the player letterboxes anything else.
                    AspectRatio(
                      aspectRatio: 4 / 5,
                      child: VideoPreview(
                        path: info.filePath,
                        thumbnailPath: info.thumbnailPath,
                        start: source.start,
                        end: source.end,
                      ),
                    )
                  else
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: AspectRatio(
                        aspectRatio: 1.15,
                        child: File(info.filePath).existsSync()
                            ? Image.file(File(info.filePath), fit: BoxFit.cover, cacheWidth: 900)
                            : Container(
                                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                                child: Icon(Icons.image_outlined, size: 48, color: context.appPalette.secondaryText),
                              ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(meta, style: monoStyle(context)),
                  if (_prefetchStatus != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      _prefetchStatus!,
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  const SizedBox(height: AppSpacing.xl),
                  Text('Caption (optional)', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _caption,
                    maxLength: 700,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'Add a caption',
                      counterText: '',
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: context.appPalette.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: context.appPalette.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'This caption will appear on your Status.',
                    style: TextStyle(fontSize: 12, color: context.appPalette.secondaryText),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenPadding,
                AppSpacing.sm,
                AppSpacing.screenPadding,
                AppSpacing.sm,
              ),
              child: Column(
                children: [
                  PrimaryButton(
                    label: _busy ? 'One moment…' : _buttonLabel(quota),
                    onPressed: _busy || blocked ? null : _post,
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
