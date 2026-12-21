import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../brand.dart';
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
/// "Send in HD". Gates on the server quota (spec §4.1 `next`) before any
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
  /// still here, so "Send in HD" mostly just sends.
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
        PrefetchState.preparing => _prefetch.shrinking
            ? 'Making it smaller to fit WhatsApp… ${(_prefetch.progress * 100).round()}%'
            : 'Getting it ready in the background… ${(_prefetch.progress * 100).round()}%',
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
          _ => 'Send in HD',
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

    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    final prefetchStatus = _prefetchStatus;
    final prefetchDone = _prefetch.state == PrefetchState.ready;

    final Widget preview = source.isVideo
        ? VideoPreview(
            path: info.filePath,
            thumbnailPath: info.thumbnailPath,
            start: source.start,
            end: source.end,
            borderRadius: 0,
          )
        : File(info.filePath).existsSync()
            ? Image.file(File(info.filePath), fit: BoxFit.contain, cacheWidth: 1200)
            : Center(child: Icon(Icons.image_outlined, size: 48, color: Colors.white.withValues(alpha: 0.7)));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons over the dark preview.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      body: Column(
        children: [
          // Full-bleed preview with the back button and file facts over it.
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: const Color(0xFF0E0E10), child: preview),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.arrow_back_rounded, size: 20),
                          style: IconButton.styleFrom(
                            fixedSize: const Size(kMinTouchTarget, kMinTouchTarget),
                            backgroundColor: const Color(0x99121214),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        const Spacer(),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0x99121214),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(meta, style: monoStyle(context, color: Colors.white, weight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // The sheet: caption, background-upload status and the one action.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenPadding,
                    AppSpacing.md,
                    AppSpacing.screenPadding,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 5,
                          decoration: BoxDecoration(color: palette.border, borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          Expanded(child: Text('Ready for Status', style: textTheme.headlineSmall?.copyWith(fontSize: 28))),
                          const SizedBox(width: AppSpacing.md),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(color: palette.ink, borderRadius: BorderRadius.circular(10)),
                            child: Text(
                              'HD',
                              style: textTheme.titleMedium?.copyWith(
                                fontFamily: AppFonts.display,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: palette.onInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text('Caption (optional)',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.secondaryText)),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _caption,
                        maxLength: 700,
                        minLines: 1,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(hintText: 'It appears on your Status', counterText: ''),
                      ),
                      if (prefetchStatus != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        HdCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                padding: prefetchDone ? null : const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: prefetchDone ? palette.successSoft : scheme.primary.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: prefetchDone
                                    ? Icon(Icons.check_rounded, size: 18, color: palette.success)
                                    : const CircularProgressIndicator(strokeWidth: 2.4),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(prefetchStatus, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      PrimaryButton(
                        label: _busy ? 'One moment…' : _buttonLabel(quota),
                        icon: _busy || blocked ? null : Icons.arrow_forward_rounded,
                        onPressed: _busy || blocked ? null : _post,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Arrives in your WhatsApp chat with $kChatName',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.secondaryText),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
