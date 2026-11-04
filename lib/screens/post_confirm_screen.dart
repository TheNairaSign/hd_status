import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_models.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/linked_number.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backend.addListener(_onBackend);
    if (_backend.linked) {
      _backend.refreshQuota().then((_) {}, onError: (_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _backend.removeListener(_onBackend);
    _caption.dispose();
    super.dispose();
  }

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
    final quota = _backend.linked ? _backend.quota : null;
    setState(() => _busy = true);
    try {
      if (_rewardPending) {
        if (!await _recheckReward()) return;
      } else {
        switch (quota?.next) {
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
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HdPostFlowScreen(sources: [widget.source.withCaption(caption.isEmpty ? null : caption)]),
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
          QuotaNext.watchAd => 'Watch an ad to post',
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
                  const SizedBox(height: AppSpacing.md),
                  LinkedNumberCard(enabled: !_busy),
                  if (_backend.linked) const SizedBox(height: AppSpacing.sm),
                  _QuotaCard(backend: _backend),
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

class _QuotaCard extends StatelessWidget {
  const _QuotaCard({required this.backend});

  final HdBackend backend;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final textTheme = Theme.of(context).textTheme;
    final q = backend.quota;

    final String title;
    final String body;
    String? badge;
    var showAdHint = false;

    if (!backend.linked) {
      title = 'Sent to your own WhatsApp chat';
      body =
          "We'll prepare your post, then ask you to connect WhatsApp once. Your HD post arrives in "
          'your chat with HD Status, ready to forward to Status.';
    } else if (q == null) {
      title = 'Checking your HD posts…';
      body = 'This post uses 1 HD post.';
    } else {
      final plural = q.dailyAllowance == 1 ? 'post' : 'posts';
      switch (q.next) {
        case QuotaNext.allowance:
          title = '${q.allowanceRemaining} of ${q.dailyAllowance} ${q.isPro ? '' : 'free '}HD $plural left today';
          body = 'This post uses 1 HD post. Resets at midnight.';
          badge = q.isPro ? 'PRO' : 'FREE';
          showAdHint = !q.isPro && q.adsEnabled;
        case QuotaNext.bonus:
          title = '${q.bonusCredits} bonus HD ${q.bonusCredits == 1 ? 'post' : 'posts'}';
          body = "Today's allowance is used, so this post uses 1 bonus post.";
          badge = 'BONUS';
        case QuotaNext.adReady:
          title = 'HD post unlocked';
          body = 'Thanks for watching. Your next HD post is ready to send.';
          badge = 'AD';
        case QuotaNext.watchAd:
          title = "You've used today's free HD posts";
          body = 'Watch a short ad to unlock another and keep posting, or go Pro for more.';
          badge = 'FREE';
        case QuotaNext.upgrade:
          title = "You've used today's free HD posts";
          body = 'Go Pro for more HD posts a day. Your free posts reset at midnight.';
          badge = 'FREE';
        case QuotaNext.limitReached:
          title = "You've reached today's HD limit";
          body = 'HD posts reset at midnight.';
          badge = 'PRO';
        case QuotaNext.unavailable:
          title = "HD posting isn't available in your region yet";
          body = "We'll let you know when it's available.";
      }
    }

    return HdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(title, style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(badge, style: monoStyle(context, size: 10, weight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(body, style: TextStyle(fontSize: 13, height: 1.4, color: palette.secondaryText)),
          if (showAdHint) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: AppSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(Icons.play_arrow_rounded, size: 14, color: Theme.of(context).colorScheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Out of HD posts? Watch a short ad to unlock another and keep posting.',
                    style: TextStyle(fontSize: 13, height: 1.4, color: palette.secondaryText),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
