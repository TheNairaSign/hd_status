import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' show RequestAbortedException;

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../api/api_models.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/dev_connect.dart';
import '../widgets/primary_button.dart';

enum _Phase { preparing, connect, waiting, connected, unlock, unlocking, rewardPending, sending, ready, failed, limit, unavailable }

enum _SendStep { uploading, sending, processing, sent, delivered }

class _Stop implements Exception {
  const _Stop();
}

/// The whole HD post, for one item or a run of Status clips:
///
///   Preparing → (Connect → Waiting → Connected) → (Unlock) → Sending → Ready
///
/// Media is prepared before connecting (the 2.0 designs: "Your HD post is
/// prepared. One step left before we send it."), and every server rule is
/// re-checked at send time — the POST /v1/send error codes (spec §1) map
/// back onto these phases, so a window that closes mid-flow, a used-up
/// allowance or a region switch-off all land somewhere the user can act.
class HdPostFlowScreen extends StatefulWidget {
  const HdPostFlowScreen({super.key, required this.sources});

  final List<HdPostSource> sources;

  @override
  State<HdPostFlowScreen> createState() => _HdPostFlowScreenState();
}

class _HdPostFlowScreenState extends State<HdPostFlowScreen> with WidgetsBindingObserver {
  final _backend = HdBackend.instance;
  late final HdMediaPreparer _preparer;

  _Phase _phase = _Phase.preparing;
  int _index = 0;
  final List<SendJob> _sent = [];
  bool _disposed = false;

  /// Set once this route is on its way out, so a stop from the flow and a
  /// back gesture never both pop.
  bool _closing = false;

  // Preparing
  PrepareStage _stage = PrepareStage.reading;
  double _prepareProgress = 0;
  PreparedMedia? _prepared;

  // Connecting
  bool _reconnecting = false;
  bool _firstConnect = false;
  LinkStart? _link;
  bool _linkLoading = false;
  bool _waitingForResume = false;
  bool _polling = false;
  bool _waitFailed = false;
  DateTime? _pollDeadline;
  Timer? _ticker;

  // Sending
  String? _objectKey;
  int _uploadSent = 0;
  int _uploadTotal = 0;
  _SendStep _sendStep = _SendStep.uploading;
  Completer<void>? _abortUpload;

  // Failure / user decisions
  String _failMessage = '';
  Completer<bool>? _decision;

  /// The item being worked on. After the run finishes, [_index] is one past
  /// the end, and the Ready screen still reads the thumbnail and type from
  /// here, so it falls back to the last item instead of overrunning the list.
  HdPostSource get _current => widget.sources[_index < widget.sources.length ? _index : widget.sources.length - 1];
  bool get _multi => widget.sources.length > 1;
  String get _clipPrefix => _multi ? 'Clip ${_index + 1} of ${widget.sources.length} · ' : '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _preparer = HdMediaPreparer(config: _backend.config!);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _preparer.cancel();
    _abortUpload?.complete();
    _resolve(false);
    super.dispose();
  }

  void _set(VoidCallback fn) {
    if (!_disposed && mounted) setState(fn);
  }

  /// Waits for the user to press a button on the current phase.
  Future<bool> _awaitDecision() {
    _decision = Completer<bool>();
    return _decision!.future;
  }

  void _resolve(bool value) {
    final d = _decision;
    if (d != null && !d.isCompleted) d.complete(value);
  }

  // ---------------------------------------------------------------- flow

  Future<void> _run() async {
    try {
      while (_index < widget.sources.length) {
        await _postCurrent();
        _index++;
        _prepared = null;
        _objectKey = null;
      }
      unawaited(_backend.refreshQuota().then((_) {}, onError: (_) {}));
      _set(() => _phase = _Phase.ready);
    } on _Stop {
      // Ended by the user or a terminal state; terminal phases already show
      // why. Otherwise show what was sent, or leave if nothing was.
      final terminal = _phase == _Phase.failed || _phase == _Phase.limit || _phase == _Phase.unavailable;
      if (terminal) return;
      if (_sent.isNotEmpty) {
        _set(() => _phase = _Phase.ready);
      } else if (mounted && !_closing) {
        _closing = true;
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _postCurrent() async {
    _prepared ??= await _prepare();
    await _ensureConnected();
    await _ensureQuota();

    while (true) {
      try {
        if (_objectKey == null) await _upload();
        final job = await _send();
        _sent.add(job);
        await _track(job);
        return;
      } on ApiException catch (e) {
        await _handleSendError(e);
      }
    }
  }

  Future<PreparedMedia> _prepare() async {
    _set(() {
      _phase = _Phase.preparing;
      _stage = PrepareStage.reading;
      _prepareProgress = 0;
    });
    while (true) {
      try {
        return await _preparer.prepare(
          _current,
          onProgress: (stage, progress) => _set(() {
            _stage = stage;
            _prepareProgress = progress;
          }),
        );
      } on HdPrepareException catch (e) {
        if (_disposed) throw const _Stop();
        if (!await _fail(e.message)) throw const _Stop();
        _set(() => _phase = _Phase.preparing);
      }
    }
  }

  Future<void> _ensureConnected({bool forceReconnect = false}) async {
    var session = _backend.session;
    if (!forceReconnect && session.linked && session.windowOpen) return;
    try {
      session = await _backend.refreshSession();
    } on ApiException {
      // Use the cached session.
    }
    if (!forceReconnect && session.linked && session.windowOpen) return;

    _reconnecting = session.linked;
    _firstConnect = !session.linked;
    _waitFailed = false;
    _set(() => _phase = _Phase.connect);
    if (!_reconnecting) unawaited(_loadLink());

    final connected = await _awaitDecision();
    if (!connected) throw const _Stop();

    if (_firstConnect) {
      _set(() => _phase = _Phase.connected);
      if (!await _awaitDecision()) throw const _Stop();
    }
  }

  Future<void> _ensureQuota({bool forceAd = false}) async {
    Quota quota;
    try {
      quota = await _backend.refreshQuota();
    } on ApiException {
      return; // /v1/send re-checks; don't block on a flaky quota call.
    }
    final next = forceAd && quota.canPostNow ? QuotaNext.watchAd : quota.next;
    switch (next) {
      case QuotaNext.allowance:
      case QuotaNext.bonus:
      case QuotaNext.adReady:
        return;
      case QuotaNext.watchAd:
        _set(() => _phase = _Phase.unlock);
        if (!await _awaitDecision()) throw const _Stop();
      case QuotaNext.upgrade:
        if (!mounted) throw const _Stop();
        final pro = await HdGate.paywall(context);
        if (!pro) throw const _Stop();
      case QuotaNext.limitReached:
        _set(() => _phase = _Phase.limit);
        throw const _Stop();
      case QuotaNext.unavailable:
        _set(() => _phase = _Phase.unavailable);
        throw const _Stop();
    }
  }

  Future<void> _upload() async {
    final prepared = _prepared!;
    _set(() {
      _phase = _Phase.sending;
      _sendStep = _SendStep.uploading;
      _uploadSent = 0;
      _uploadTotal = prepared.sizeBytes;
    });
    final ticket = await _backend.api.mediaUploadUrl(
      kind: _current.kind,
      contentType: prepared.contentType,
      sizeBytes: prepared.sizeBytes,
    );
    _abortUpload = Completer<void>();
    try {
      await _backend.api.upload(
        ticket,
        File(prepared.path),
        abortTrigger: _abortUpload!.future,
        onProgress: (sent, total) => _set(() {
          _uploadSent = sent;
          _uploadTotal = total;
        }),
      );
    } on RequestAbortedException {
      throw const _Stop();
    }
    _objectKey = ticket.objectKey;
  }

  Future<SendJob> _send() async {
    _set(() {
      _phase = _Phase.sending;
      _sendStep = _SendStep.sending;
    });
    final job = await _backend.api.send(
      kind: _current.kind,
      objectKey: _objectKey!,
      caption: _current.caption,
    );
    _set(() => _sendStep = job.status == SendStatus.processing ? _SendStep.processing : _SendStep.sent);
    return job;
  }

  /// Spec §4.5: poll GET /v1/send/{id} every 3 s for up to 60 s. For a run
  /// of clips only the last one is followed to delivery — the earlier ones
  /// are already queued in WhatsApp and holding the run would just slow it.
  /// Polls every 3 s: for up to 5 minutes while the server is still
  /// `processing` the video (a long clip can take a couple of minutes),
  /// then up to 60 s more for WhatsApp delivery.
  Future<void> _track(SendJob job) async {
    final isLast = _index == widget.sources.length - 1;
    if (!isLast) return;
    final processingDeadline = DateTime.now().add(const Duration(minutes: 5));
    DateTime? deliveryDeadline =
        job.status == SendStatus.processing ? null : DateTime.now().add(const Duration(seconds: 60));
    var current = job;
    while (!current.isTerminal && !_disposed) {
      final now = DateTime.now();
      if (deliveryDeadline == null ? now.isAfter(processingDeadline) : now.isAfter(deliveryDeadline)) break;
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        current = await _backend.api.sendStatus(job.id);
      } on ApiException {
        continue;
      }
      if (current.status != SendStatus.processing && deliveryDeadline == null) {
        deliveryDeadline = DateTime.now().add(const Duration(seconds: 60));
      }
      if (current.status == SendStatus.sent || current.status == SendStatus.accepted) {
        _set(() => _sendStep = _SendStep.sent);
      }
    }
    if (current.status == SendStatus.failed) {
      _sent.removeLast();
      _objectKey = null; // storage may already be cleaned up; re-upload on retry
      // The server's own reason when it gives one (e.g. "unreadable file",
      // "video too long", "couldn't prepare video").
      final reason = current.error;
      final base = reason == null || reason.isEmpty ? "WhatsApp couldn't deliver this post." : reason;
      final msg = current.refunded ? "$base It wasn't counted, so you can try again." : '$base Please try again.';
      if (!await _fail(msg)) throw const _Stop();
      throw ApiException(status: 0, code: ApiErrorCode.sendFailed, message: msg, details: {'retry': true});
    }
    if (current.inChat) _set(() => _sendStep = _SendStep.delivered);
  }

  Future<void> _handleSendError(ApiException e) async {
    // Re-thrown from _track after the user already chose to retry.
    if (e.details is Map && (e.details as Map)['retry'] == true) return;

    switch (e.code) {
      case ApiErrorCode.windowExpired:
        await _ensureConnected(forceReconnect: true);
      case ApiErrorCode.unauthorized:
        await _ensureConnected();
      case ApiErrorCode.adRequired:
        await _ensureQuota(forceAd: true);
      case ApiErrorCode.upgradeRequired:
        if (!mounted) throw const _Stop();
        if (!await HdGate.paywall(context)) throw const _Stop();
      case ApiErrorCode.dailyLimitReached:
        _set(() => _phase = _Phase.limit);
        throw const _Stop();
      case ApiErrorCode.serverHdUnavailable:
        _set(() => _phase = _Phase.unavailable);
        throw const _Stop();
      case ApiErrorCode.mediaNotFound:
        _objectKey = null;
        if (!await _fail('The upload expired before it was sent. Try again to upload it once more.')) {
          throw const _Stop();
        }
      default:
        if (!await _fail(e.message)) throw const _Stop();
    }
  }

  /// Shows the failed state; resolves true for "Try again".
  Future<bool> _fail(String message) async {
    _set(() {
      _phase = _Phase.failed;
      _failMessage = message;
    });
    return _awaitDecision();
  }

  // ------------------------------------------------------- connect / wait

  Future<void> _loadLink() async {
    _set(() => _linkLoading = true);
    try {
      final link = await _backend.startLink();
      _set(() => _link = link);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      _set(() => _linkLoading = false);
    }
  }

  Future<void> _openWhatsApp() async {
    String? url;
    if (_reconnecting) {
      url = _backend.reconnectLink;
    } else {
      final expired = _link?.expiresAt?.isBefore(DateTime.now()) ?? true;
      if (_link == null || expired) await _loadLink();
      url = _link?.waLink;
    }
    if (url == null) return;
    final opened = await HdGate.openExternal(url);
    if (!opened) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("We couldn't open WhatsApp. Is it installed on this phone?")),
        );
      }
      return;
    }
    _set(() {
      _phase = _Phase.waiting;
      _waitFailed = false;
      _waitingForResume = true;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForResume) {
      _waitingForResume = false;
      _startPolling();
    }
    if (state == AppLifecycleState.resumed && _phase == _Phase.rewardPending) _recheckReward();
  }

  /// Spec §3.2/§3.3: poll the session every 2 s for up to 60 s once the
  /// user is back from WhatsApp.
  Future<void> _startPolling() async {
    if (_polling) return;
    _polling = true;
    _pollDeadline = DateTime.now().add(const Duration(seconds: 60));
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _set(() {}));
    _set(() => _waitFailed = false);

    final ok = await _backend.pollSession(
      (s) => s.linked && s.windowOpen,
      cancelled: () => _disposed || _phase != _Phase.waiting,
    );
    _ticker?.cancel();
    _polling = false;
    if (_disposed || _phase != _Phase.waiting) return;
    if (ok) {
      _resolve(true);
    } else {
      _set(() => _waitFailed = true);
    }
  }

  /// Dev backend only: POST /dev/inbound with the user's number and the
  /// same text WhatsApp would have delivered, then check the session as
  /// usual (spec §11.1).
  Future<void> _devConnect(String phone) async {
    String text;
    if (_reconnecting) {
      text = 'Hi HD Status, reconnect me';
    } else {
      if (_link == null || (_link!.expiresAt?.isBefore(DateTime.now()) ?? true)) await _loadLink();
      final link = _link;
      if (link == null) return;
      text = link.prefilledText;
    }
    try {
      await _backend.devInbound(phone: phone, text: text);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    _set(() {
      _phase = _Phase.waiting;
      _waitFailed = false;
    });
    unawaited(_startPolling());
  }

  // --------------------------------------------------------------- unlock

  Future<void> _watchAd() async {
    if (_phase == _Phase.unlocking) return; // repeated taps
    _set(() => _phase = _Phase.unlocking);
    final result = await HdGate.unlockWithAd();
    if (_disposed) return;
    switch (result) {
      case AdUnlock.unlocked:
        _resolve(true);
      case AdUnlock.pending:
        _set(() => _phase = _Phase.rewardPending);
      case AdUnlock.cancelled:
      case AdUnlock.failed:
      case AdUnlock.notAllowed:
        _set(() => _phase = _Phase.unlock);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(HdGate.adProblemMessage(result))));
        }
    }
  }

  bool _rechecking = false;

  /// An earned reward the server hadn't confirmed yet: ask again, never by
  /// showing another ad.
  Future<void> _recheckReward() async {
    if (_rechecking || _phase != _Phase.rewardPending) return;
    _set(() => _rechecking = true);
    final result = await HdGate.recheckReward();
    if (_disposed) return;
    _set(() => _rechecking = false);
    if (result == AdUnlock.unlocked) {
      _resolve(true);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Still waiting for Google to confirm your reward. Try again in a moment.')),
      );
    }
  }

  Future<void> _goProFromUnlock() async {
    final pro = await HdGate.paywall(context);
    if (pro) _resolve(true);
  }

  Future<void> _goProFromLimit() async {
    final pro = await HdGate.paywall(context);
    if (!pro || !mounted) return;
    // Resume the remaining items with the new allowance.
    final remaining = widget.sources.sublist(_index);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: remaining)),
    );
  }

  Future<void> _cancel() async {
    if (_phase == _Phase.preparing) await _preparer.cancel();
    final abort = _abortUpload;
    if (abort != null && !abort.isCompleted) abort.complete();
    if (_closing) return;
    _closing = true;
    _resolve(false);
    if (mounted) Navigator.of(context).pop();
  }

  void _postAnother() => Navigator.of(context).popUntil((r) => r.isFirst);

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final terminal = _phase == _Phase.ready ||
        _phase == _Phase.failed ||
        _phase == _Phase.limit ||
        _phase == _Phase.unavailable;
    return PopScope(
      canPop: terminal ||
          _phase == _Phase.connect ||
          _phase == _Phase.connected ||
          _phase == _Phase.unlock ||
          _phase == _Phase.rewardPending,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closing = true;
          _resolve(false);
        } else {
          _cancel();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
            child: switch (_phase) {
              _Phase.preparing => _buildPreparing(context),
              _Phase.connect => _buildConnect(context),
              _Phase.waiting => _buildWaiting(context),
              _Phase.connected => _buildConnected(context),
              _Phase.unlock => _buildUnlock(context),
              _Phase.unlocking => _buildUnlocking(context),
              _Phase.rewardPending => _buildRewardPending(context),
              _Phase.sending => _buildSending(context),
              _Phase.ready => _buildReady(context),
              _Phase.failed => _buildFailed(context),
              _Phase.limit => _buildLimit(context),
              _Phase.unavailable => _buildUnavailable(context),
            },
          ),
        ),
      ),
    );
  }

  String? get _thumbPath => _current.isVideo ? _current.info.thumbnailPath : _current.info.filePath;

  /// The size the prepared file aims for: the encode target for videos
  /// (~31 MB with server-side encoding, 15.5 MB before), the hard limit
  /// for photos.
  int get _limitMb {
    final c = _backend.config!;
    return _current.isVideo
        ? (hdTargetBytes(c.videoLimit) / 1000000).round()
        : (c.imageLimit.maxBytes / (1024 * 1024)).round();
  }

  Widget _bottom(List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm, top: AppSpacing.sm),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );

  Widget _title(BuildContext context, String text) => Text(
        text,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      );

  Widget _body(BuildContext context, String text) => Text(
        text,
        style: TextStyle(fontSize: 14, height: 1.45, color: context.appPalette.secondaryText),
      );

  Widget _buildPreparing(BuildContext context) {
    final video = _current.isVideo;
    final asIs = video && canUploadUnchanged(_current, _backend.config!.videoLimit);
    final encodeLabel = asIs
        ? 'Checking your video'
        : video
            ? 'Encoding H.264 to fit $_limitMb MB'
            : 'Preparing a JPEG under $_limitMb MB';
    return PreparingView(
      thumbPath: _thumbPath,
      isVideo: video,
      title: '$_clipPrefix$encodeLabel',
      subtitle: asIs
          ? 'Uploading as it is · no re-encode'
          : video
              ? 'For WhatsApp · H.264 · up to $_limitMb MB'
              : 'For WhatsApp · JPEG · up to $_limitMb MB',
      steps: [video ? 'Reading video' : 'Reading photo', encodeLabel, 'Checking the file'],
      stageIndex: _stage.index,
      progress: switch (_stage) {
        PrepareStage.reading => 0.05,
        PrepareStage.encoding => 0.05 + _prepareProgress * 0.85,
        PrepareStage.checking => 0.95,
      },
      onCancel: _cancel,
    );
  }

  Widget _buildConnect(BuildContext context) {
    final palette = context.appPalette;
    final primary = Theme.of(context).colorScheme.primary;
    final message = _reconnecting
        ? (Uri.tryParse(_backend.reconnectLink ?? '')?.queryParameters['text'] ?? 'Hi HD Status, reconnect me')
        : (_link?.prefilledText ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BackLink(onTap: _cancel),
        Expanded(
          child: ListView(
            children: [
              const SizedBox(height: AppSpacing.sm),
              HdCard(
                color: primary.withValues(alpha: 0.08),
                borderColor: Colors.transparent,
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    MediaThumb(path: _thumbPath, size: 40, isVideo: _current.isVideo, radius: 8),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        _multi
                            ? 'Your HD clips are being prepared. One step left before we send them.'
                            : 'Your HD post is prepared. One step left before we send it.',
                        style: const TextStyle(fontSize: 13, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              _title(context, _reconnecting ? 'Reconnect your WhatsApp' : 'Connect your WhatsApp'),
              const SizedBox(height: AppSpacing.sm),
              _body(
                context,
                _reconnecting
                    ? 'WhatsApp lets us send to you for 24 hours after your last message, and that time ran '
                        'out. Tap below, then press Send in WhatsApp to open it again.'
                    : 'We send HD posts to your own WhatsApp chat. Tap below, then press Send in WhatsApp. '
                        'You only do this once.',
              ),
              const SizedBox(height: AppSpacing.xl),
              HdCard(
                color: palette.border.withValues(alpha: 0.25),
                borderColor: Colors.transparent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(8)),
                          child: Icon(Icons.stop_rounded, size: 18, color: Theme.of(context).colorScheme.onPrimary),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('HD Status', style: TextStyle(fontWeight: FontWeight.w600)),
                            Text('WhatsApp chat', style: TextStyle(fontSize: 12, color: palette.secondaryText)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 56),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: palette.border),
                            ),
                            child: _linkLoading && message.isEmpty
                                ? const SizedBox(
                                    height: 18, child: LinearProgressIndicator(minHeight: 2))
                                : Text(message, style: const TextStyle(fontSize: 13)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(20)),
                          child: Text('Send',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: Theme.of(context).colorScheme.onPrimary)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              _Bullet(_reconnecting
                  ? "The message is already typed. Just press Send."
                  : 'The message is already typed. The code in it expires after 15 minutes.'),
              const _Bullet(
                  "WhatsApp lets us send to you for 24 hours after your last message to us. We'll remind you to reconnect."),
            ],
          ),
        ),
        if (ApiConfig.devRoutes)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
            child: DevConnectPanel(
              label: _reconnecting ? 'Reconnect' : 'Connect',
              onConnect: _devConnect,
            ),
          )
        else
          _bottom([
            PrimaryButton(
              label: 'Open WhatsApp and send',
              onPressed: (_linkLoading && !_reconnecting) ? null : _openWhatsApp,
            ),
          ]),
      ],
    );
  }

  Widget _buildWaiting(BuildContext context) {
    final left = _pollDeadline == null
        ? const Duration(seconds: 60)
        : _pollDeadline!.difference(DateTime.now());
    final secs = left.isNegative ? 0 : left.inSeconds;
    final (title, body) = _waitFailed
        ? waitFailureCopy(_backend.lastPoll)
        : (
            'Waiting for your message…',
            "Press Send in WhatsApp, then come back here. We'll keep checking for up to 60 seconds.",
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_waitFailed)
                      Icon(Icons.error_outline_rounded, size: 40, color: context.appPalette.secondaryText)
                    else
                      const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
                    const SizedBox(height: AppSpacing.lg),
                    _title(context, title),
                    const SizedBox(height: AppSpacing.sm),
                    _body(context, body),
                    const SizedBox(height: AppSpacing.lg),
                    if (!_waitFailed)
                      HdCard(
                        color: context.appPalette.border.withValues(alpha: 0.3),
                        borderColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
                        child: Row(
                          children: [
                            Text(_polling ? 'Checking' : 'Waiting for you to come back', style: monoStyle(context)),
                            const Spacer(),
                            if (_polling) Text('0:${secs.toString().padLeft(2, '0')} left', style: monoStyle(context)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _bottom([
          if (ApiConfig.devRoutes) ...[
            if (_waitFailed) ...[
              PrimaryButton(label: 'Try again', onPressed: () => _set(() => _phase = _Phase.connect)),
              SecondaryButton(label: 'Check again', onPressed: _startPolling),
            ],
          ] else if (_waitFailed) ...[
            PrimaryButton(label: 'Open WhatsApp again', onPressed: _openWhatsApp),
            SecondaryButton(label: 'Check again', onPressed: _startPolling),
          ] else
            OutlineActionButton(label: 'Open WhatsApp again', onPressed: _openWhatsApp),
        ]),
      ],
    );
  }

  Widget _buildConnected(BuildContext context) {
    final user = _backend.session.user;
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
          child: Icon(Icons.check_rounded, color: primary),
        ),
        const SizedBox(height: AppSpacing.lg),
        _title(context, 'WhatsApp connected'),
        const SizedBox(height: AppSpacing.sm),
        _body(context,
            "WhatsApp only lets us send to you for 24 hours after your last message. We'll remind you before it runs out."),
        const SizedBox(height: AppSpacing.xl),
        HdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow('Connected WhatsApp'),
              const SizedBox(height: AppSpacing.sm),
              Text(user?.phone ?? '', style: monoStyle(context, size: 19, color: Theme.of(context).colorScheme.onSurface, weight: FontWeight.w600)),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Container(width: 7, height: 7, decoration: BoxDecoration(color: primary, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text('Connected · ${formatWindow(user?.windowRemaining ?? Duration.zero)} left',
                      style: TextStyle(fontSize: 13, color: context.appPalette.secondaryText)),
                ],
              ),
            ],
          ),
        ),
        const Spacer(flex: 4),
        _bottom([
          PrimaryButton(label: _multi ? 'Send my HD clips' : 'Send my HD post', onPressed: () => _resolve(true)),
        ]),
      ],
    );
  }

  Widget _buildUnlock(BuildContext context) {
    final q = _backend.quota;
    final canWatch = q?.adsEnabled ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BackLink(onTap: () => _resolve(false)),
        const Spacer(flex: 2),
        Icon(Icons.play_circle_outline_rounded, size: 44, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: AppSpacing.lg),
        _title(context, _multi ? 'Unlock clip ${_index + 1}' : 'Unlock this HD post'),
        const SizedBox(height: AppSpacing.sm),
        _body(
          context,
          "You've used today's free HD posts. Watch a short ad to unlock one more"
          "${_multi ? ' for this clip' : ''}, or go Pro for more HD posts a day.",
        ),
        if (_sent.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('${_sent.length} of ${widget.sources.length} sent so far', style: monoStyle(context)),
        ],
        const Spacer(flex: 3),
        _bottom([
          if (canWatch) PrimaryButton(label: 'Watch ad', onPressed: _watchAd),
          const SizedBox(height: AppSpacing.sm),
          OutlineActionButton(label: 'Go Pro for more HD posts', onPressed: _goProFromUnlock),
          SecondaryButton(label: _sent.isEmpty ? 'Not now' : 'Stop here', onPressed: () => _resolve(false)),
        ]),
      ],
    );
  }

  Widget _buildRewardPending(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Icon(Icons.hourglass_top_rounded, size: 44, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: AppSpacing.lg),
        _title(context, 'Confirming your reward'),
        const SizedBox(height: AppSpacing.sm),
        _body(
          context,
          "You watched the ad to the end. We're waiting for Google to confirm it, which usually takes a few "
          "seconds but can take longer. You won't need to watch another ad for this post.",
        ),
        const Spacer(flex: 4),
        _bottom([
          PrimaryButton(label: _rechecking ? 'Checking…' : 'Check again', onPressed: _rechecking ? null : _recheckReward),
          SecondaryButton(label: 'Stop here', onPressed: () => _resolve(false)),
        ]),
      ],
    );
  }

  Widget _buildUnlocking(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(height: AppSpacing.lg),
        _title(context, 'Unlocking your HD post…'),
        const SizedBox(height: AppSpacing.sm),
        _body(context, 'This takes a few seconds after the ad ends.'),
        const Spacer(flex: 4),
      ],
    );
  }

  Widget _buildSending(BuildContext context) {
    final uploading = _sendStep == _SendStep.uploading;
    final pct = _uploadTotal == 0 ? 0.0 : _uploadSent / _uploadTotal;
    final label = switch (_sendStep) {
      _SendStep.uploading => 'Uploading',
      _SendStep.sending => 'Sending',
      _SendStep.processing => 'Preparing your HD video…',
      _SendStep.sent => 'Sent to your chat',
      _SendStep.delivered => 'Delivered',
    };
    // Videos get a server-side preparing step when the server does the
    // final encode; photos and older servers go straight to sending.
    final showPrepared = _current.isVideo && (_backend.config?.videoLimit.serverEncodes ?? false);
    final step = _sendStep.index;
    StepMark mark({required bool done, required bool active}) =>
        done ? StepMark.done : (active ? StepMark.active : StepMark.pending);
    final uploadedMark = mark(done: !uploading, active: uploading);
    final preparedMark = mark(
      done: step >= _SendStep.sent.index,
      active: _sendStep == _SendStep.sending || _sendStep == _SendStep.processing,
    );
    final sentMark = mark(
      done: _sendStep == _SendStep.delivered,
      active: _sendStep == _SendStep.sent ||
          (!showPrepared && (_sendStep == _SendStep.sending || _sendStep == _SendStep.processing)),
    );
    final deliveredMark = mark(done: _sendStep == _SendStep.delivered, active: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xl),
        _title(context, 'Sending in HD'),
        const SizedBox(height: AppSpacing.xs),
        _body(
          context,
          '${_clipPrefix}Sending to your WhatsApp chat with HD Status'
          '${_backend.session.user?.phone == null ? '' : ' on ${_backend.session.user!.phone}'}.',
        ),
        const SizedBox(height: AppSpacing.xl),
        HdCard(
          child: Column(
            children: [
              Row(
                children: [
                  MediaThumb(path: _thumbPath, size: 44, isVideo: _current.isVideo),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          uploading
                              ? '${(_uploadSent / 1e6).toStringAsFixed(1)} of ${(_uploadTotal / 1e6).toStringAsFixed(1)} MB'
                              : _sendStep == _SendStep.processing
                                  ? 'Can take a couple of minutes for a long clip'
                                  : formatBytes(_uploadTotal),
                          style: monoStyle(context, size: 12),
                        ),
                      ],
                    ),
                  ),
                  if (uploading)
                    Text('${(pct * 100).round()}%',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: uploading ? pct : null, minHeight: 6),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        HdCard(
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
        ),
        const SizedBox(height: AppSpacing.md),
        Center(
          child: Text(
            'Files are deleted from our servers once WhatsApp has them.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: context.appPalette.secondaryText),
          ),
        ),
        const Spacer(),
        _bottom([OutlineActionButton(label: uploading ? 'Cancel' : 'Close', onPressed: _cancel)]),
      ],
    );
  }

  Widget _buildReady(BuildContext context) {
    final total = widget.sources.length;
    final sent = _sent.length;
    final noun = _current.isVideo || _multi ? 'video' : 'photo';
    final body = _multi
        ? 'Your ${sent == 1 ? 'clip is' : '$sent clips are'} in your chat with HD Status. '
            'Forward ${sent == 1 ? 'it' : 'them in order'} to post to Status.'
        : 'Your HD $noun is in your chat with HD Status. Forward it to post it to Status.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton.outlined(
            onPressed: _postAnother,
            icon: const Icon(Icons.close, size: 18),
            style: IconButton.styleFrom(side: BorderSide(color: context.appPalette.border)),
          ),
        ),
        _title(context, 'Ready in WhatsApp'),
        const SizedBox(height: AppSpacing.sm),
        _body(context, body),
        if (_multi && sent < total) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('$sent of $total clips sent. Open this video again to send the rest.', style: monoStyle(context)),
        ],
        const SizedBox(height: AppSpacing.xl),
        _ReadyStep(n: 1, title: 'Open the HD Status chat', icon: Icons.chat_outlined),
        const SizedBox(height: AppSpacing.sm),
        _ReadyStep(n: 2, title: 'Long-press the $noun', icon: Icons.touch_app_outlined, thumb: _thumbPath),
        const SizedBox(height: AppSpacing.sm),
        _ReadyStep(n: 3, title: 'Forward → My status', icon: Icons.forward_outlined),
        const Spacer(),
        _bottom([
          PrimaryButton(
            label: 'Open WhatsApp chat',
            onPressed: () => HdGate.openExternal(_backend.config!.chatLink),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlineActionButton(label: 'Post another', onPressed: _postAnother),
        ]),
      ],
    );
  }

  Widget _buildFailed(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Icon(Icons.error_outline_rounded, size: 44, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: AppSpacing.lg),
        _title(context, _multi ? 'Clip ${_index + 1} didn\'t send' : "Your HD post didn't send"),
        const SizedBox(height: AppSpacing.sm),
        _body(context, _failMessage),
        if (_sent.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('${_sent.length} of ${widget.sources.length} sent so far', style: monoStyle(context)),
        ],
        const Spacer(flex: 4),
        _bottom([
          PrimaryButton(label: 'Try again', onPressed: () => _resolve(true)),
          const SizedBox(height: AppSpacing.sm),
          OutlineActionButton(label: 'Close', onPressed: _postAnother),
        ]),
      ],
    );
  }

  Widget _buildLimit(BuildContext context) {
    final isPro = _backend.isPro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Icon(Icons.hourglass_bottom_rounded, size: 44, color: context.appPalette.secondaryText),
        const SizedBox(height: AppSpacing.lg),
        _title(context, isPro ? "You've reached today's HD limit" : "You've used today's HD posts"),
        const SizedBox(height: AppSpacing.sm),
        _body(context, 'HD posts reset at midnight. Come back then to send this one.'),
        if (_sent.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('${_sent.length} of ${widget.sources.length} sent before the limit', style: monoStyle(context)),
        ],
        const Spacer(flex: 4),
        _bottom([
          if (!isPro) ...[
            PrimaryButton(label: 'Go Pro for more HD posts', onPressed: _goProFromLimit),
            const SizedBox(height: AppSpacing.sm),
          ],
          OutlineActionButton(label: 'Close', onPressed: _postAnother),
        ]),
      ],
    );
  }

  Widget _buildUnavailable(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(flex: 3),
        Icon(Icons.public_off_rounded, size: 44, color: context.appPalette.secondaryText),
        const SizedBox(height: AppSpacing.lg),
        _title(context, "HD posting isn't available in your region yet"),
        const SizedBox(height: AppSpacing.sm),
        _body(context, "Nothing was used up. We'll let you know in the app when HD posting reaches your region."),
        const Spacer(flex: 4),
        _bottom([
          PrimaryButton(label: 'Close', onPressed: _postAnother),
        ]),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 10),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle),
            ),
          ),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 13, height: 1.45, color: context.appPalette.secondaryText)),
          ),
        ],
      ),
    );
  }
}

class _ReadyStep extends StatelessWidget {
  const _ReadyStep({required this.n, required this.title, required this.icon, this.thumb});

  final int n;
  final String title;
  final IconData icon;
  final String? thumb;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return HdCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: context.appPalette.border.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
            ),
            child: thumb != null
                ? Padding(padding: const EdgeInsets.all(10), child: MediaThumb(path: thumb, size: 44, radius: 6))
                : Icon(icon, color: primary),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow('Step $n', color: primary),
                const SizedBox(height: 2),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Title + body for a connect check that timed out, chosen from what the
/// polling actually saw, so a server/network problem isn't reported as
/// "we didn't get your message".
(String, String) waitFailureCopy(PollReport? poll) {
  if (poll != null && poll.allFailed) {
    final e = poll.lastError;
    return (
      "We couldn't check with HD Status",
      'Your message may have arrived, but every check failed'
          '${e != null ? ' (${e.code == 'NETWORK' ? 'no connection' : e.code})' : ''}. '
          'Check your connection, then tap Check again.',
    );
  }
  final session = poll?.lastSession;
  if (session != null && session.linked && !session.windowOpen) {
    return (
      'Your number is linked, but the chat is closed',
      "We haven't received a new message from you in the last 24 hours. "
          'Send any message to HD Status in WhatsApp, then tap Check again.',
    );
  }
  return (
    "We didn't get your message",
    'Make sure you pressed Send in WhatsApp, then try again. Nothing has been used up.',
  );
}
