import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show RequestAbortedException;

import '../brand.dart';
import '../api/api_client.dart';
import '../api/api_models.dart';
import '../services/backend.dart';
import '../services/connection_reminder_service.dart';
import '../services/post_notification_service.dart';
import '../services/rewarded_ad_service.dart';
import '../widgets/hd_post_flow/sending_step_view.dart';
import 'hd_gate.dart';
import 'hd_media.dart';
import 'hd_prefetch.dart';
import 'pending_post.dart';

enum HdPostPhase {
  preparing,
  connect,
  waiting,
  connected,
  unlock,
  unlocking,
  rewardPending,
  sending,
  ready,
  failed,
  limit,
  unavailable,
}

class _Stop implements Exception {
  const _Stop();
}

/// Orchestrates the full HD post flow for one item or a run of Status clips:
///
///   Preparing → (Connect → Waiting → Connected) → (Unlock) → Sending → Ready
///
/// Media is prepared before connecting, and every server rule is re-checked at
/// send time so mid-flow window expiry, used-up allowance, or region changes
/// transition back to an actionable phase.
class HdPostFlowController extends ChangeNotifier {
  HdPostFlowController({
    required this.sources,
    required this.onRequestPaywall,
    required this.onMessage,
    required this.onCloseFlow,
    required this.onRestartRemaining,
    this.prefetch,
    HdBackend? backend,
  }) : _backend = backend ?? HdBackend.instance {
    _preparer = HdMediaPreparer(config: _backend.config!);
  }

  final List<HdPostSource> sources;
  final Future<bool> Function() onRequestPaywall;
  final void Function(String message) onMessage;
  final VoidCallback onCloseFlow;
  final void Function(List<HdPostSource> remaining) onRestartRemaining;

  /// Background work Post confirm started for the first item (prepared
  /// file, maybe already uploaded). Adopted instead of starting over.
  final HdPrefetch? prefetch;

  final HdBackend _backend;
  late final HdMediaPreparer _preparer;

  HdPostPhase _phase = HdPostPhase.preparing;
  int _index = 0;
  final List<SendJob> _sent = [];
  bool _disposed = false;

  /// Set once the route is on its way out, so a stop from the flow and a back
  /// gesture never both pop.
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

  /// Dev backend: the /dev/inbound call to make once the user is back from
  /// WhatsApp (standing in for the webhook the dev backend doesn't get).
  ({String phone, String text})? _pendingDevInbound;
  bool _polling = false;
  bool _waitFailed = false;
  DateTime? _pollDeadline;
  Timer? _ticker;

  // Sending
  String? _objectKey;
  int _uploadSent = 0;
  int _uploadTotal = 0;
  SendStep _sendStep = SendStep.uploading;
  Completer<void>? _abortUpload;

  // Failure / user decisions
  String _failMessage = '';
  bool _rechecking = false;
  Completer<bool>? _decision;

  // -------------------------------------------------------------- view state

  HdPostPhase get phase => _phase;
  int get index => _index;
  int get totalCount => sources.length;
  int get sentCount => _sent.length;
  bool get multi => sources.length > 1;
  String get clipPrefix => multi ? 'Clip ${_index + 1} of ${sources.length} · ' : '';

  /// The item being worked on. After the run finishes, [_index] is one past
  /// the end, and the Ready screen still reads the thumbnail and type from
  /// here, so it falls back to the last item instead of overrunning the list.
  HdPostSource get current => sources[_index < sources.length ? _index : sources.length - 1];
  String? get thumbPath => current.isVideo ? current.info.thumbnailPath : current.info.filePath;

  /// The size the prepared file aims for: the encode target for videos
  /// (~31 MB with server-side encoding, 15.5 MB before), the hard limit
  /// for photos.
  int get limitMb {
    final c = _backend.config!;
    return current.isVideo
        ? (hdTargetBytes(c.videoLimit) / 1000000).round()
        : (c.imageLimit.maxBytes / (1024 * 1024)).round();
  }

  bool get canUploadCurrentUnchanged => current.isVideo && canUploadUnchanged(current, _backend.config!.videoLimit);
  PrepareStage get stage => _stage;
  double get prepareProgress => _prepareProgress;
  bool _shrinking = false;

  /// Re-encoding a video that came out over the size limit.
  bool get shrinking => _shrinking;

  bool get reconnecting => _reconnecting;
  String get connectMessage => _reconnecting
      ? (Uri.tryParse(_backend.reconnectLink ?? '')?.queryParameters['text'] ?? 'Hi $kChatName, reconnect me')
      : (_link?.prefilledText ?? '');
  bool get connectReady => _reconnecting || !_linkLoading;

  bool get waitFailed => _waitFailed;
  bool get polling => _polling;
  int get pollSecondsLeft =>
      (_pollDeadline == null ? const Duration(seconds: 60) : _pollDeadline!.difference(DateTime.now()))
          .inSeconds
          .clamp(0, 60);
  PollReport? get lastPoll => _backend.lastPoll;

  String get phone => _backend.session.user?.phone ?? '';
  String? get optionalPhone => _backend.session.user?.phone;
  Duration get windowRemaining => _backend.session.user?.windowRemaining ?? Duration.zero;

  bool get canWatchAd => _backend.quota?.adsEnabled ?? true;
  bool get rechecking => _rechecking;

  SendStep get sendStep => _sendStep;
  int get uploadSent => _uploadSent;
  int get uploadTotal => _uploadTotal;
  bool get showPreparedStep => current.isVideo && (_backend.config?.videoLimit.serverEncodes ?? false);

  String get failMessage => _failMessage;
  bool get isPro => _backend.isPro;

  bool get canPop =>
      _phase == HdPostPhase.ready ||
      _phase == HdPostPhase.failed ||
      _phase == HdPostPhase.limit ||
      _phase == HdPostPhase.unavailable ||
      _phase == HdPostPhase.connect ||
      _phase == HdPostPhase.connected ||
      _phase == HdPostPhase.unlock ||
      _phase == HdPostPhase.rewardPending;

  // --------------------------------------------------------------- lifecycle

  void start() {
    // Saved so the post can be finished if the app is killed mid-way.
    unawaited(_pending.begin(sources));
    unawaited(_run());
  }

  final _pending = PendingPostStore.instance;

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _preparer.cancel();
    prefetch?.cancel(); // no-op once handed off
    _abortUpload?.complete();
    // The user left the flow: nothing to resume.
    unawaited(_pending.clear());
    resolve(false);
    super.dispose();
  }

  void _set(VoidCallback fn) {
    if (_disposed) return;
    fn();
    notifyListeners();
  }

  /// Waits for the user to press a button on the current phase.
  Future<bool> _awaitDecision() {
    _decision = Completer<bool>();
    return _decision!.future;
  }

  void resolve(bool value) {
    final d = _decision;
    if (d != null && !d.isCompleted) d.complete(value);
  }

  void markPopped() {
    _closing = true;
    resolve(false);
  }

  /// "video" / "photo" / "clips" for notification text.
  String get _noun => multi ? 'clips' : (current.isVideo ? 'video' : 'photo');

  void onAppResumed() {
    unawaited(PostNotificationService.instance.clear());
    if (_waitingForResume) {
      _waitingForResume = false;
      if (_pendingDevInbound != null) {
        _completeDevInbound();
      } else {
        startPolling();
      }
    }
    if (_phase == HdPostPhase.rewardPending) recheckReward();
  }

  // -------------------------------------------------------------------- flow

  Future<void> _run() async {
    try {
      while (_index < sources.length) {
        await _postCurrent();
        _index++;
        _prepared = null;
        _objectKey = null;
      }
      unawaited(_backend.refreshQuota().then((_) {}, onError: (_) {}));
      unawaited(_pending.clear());
      _set(() => _phase = HdPostPhase.ready);
      unawaited(PostNotificationService.instance.ready(inChat: _deliveryConfirmed, noun: _noun));
      unawaited(_watchDelivery());
    } on _Stop {
      // Ended by the user or a terminal state; terminal phases already show
      // why. Otherwise show what was sent, or leave if nothing was.
      final terminal =
          _phase == HdPostPhase.failed || _phase == HdPostPhase.limit || _phase == HdPostPhase.unavailable;
      if (terminal) return;
      if (_sent.isNotEmpty) {
        _set(() => _phase = HdPostPhase.ready);
      } else if (!_disposed && !_closing) {
        _closing = true;
        onCloseFlow();
      }
    }
  }

  Future<void> _postCurrent() async {
    _adRequiredRetries = 0;
    if (_index == 0 && prefetch != null && _prepared == null) await _adoptPrefetch();
    _prepared ??= await _prepare();
    unawaited(_pending.prepared(_prepared!));
    if (_objectKey != null) unawaited(_pending.uploaded(_objectKey!));
    await _ensureConnected();
    await _ensureQuota();

    while (true) {
      try {
        if (_objectKey == null) await _upload();
        final job = await _send();
        _sent.add(job);
        unawaited(_pending.sent(_index));
        await _track(job);
        return;
      } on ApiException catch (e) {
        await _handleSendError(e);
      }
    }
  }

  /// Takes over Post confirm's background work: waits for it if still
  /// running (mirroring its progress on the Preparing/Sending screens), then
  /// keeps whatever it got: the prepared file, and the upload if it made
  /// one. Anything missing is done normally afterwards.
  Future<void> _adoptPrefetch() async {
    final p = prefetch!;
    void mirror() {
      switch (p.state) {
        case PrefetchState.uploading:
          _set(() {
            _phase = HdPostPhase.sending;
            _sendStep = SendStep.uploading;
            _uploadSent = p.uploadSent;
            _uploadTotal = p.uploadTotal;
          });
        case PrefetchState.idle || PrefetchState.preparing:
          _set(() {
            _phase = HdPostPhase.preparing;
            _stage = p.stage;
            _prepareProgress = p.progress;
            _shrinking = p.shrinking;
          });
        case PrefetchState.ready || PrefetchState.failed:
          break;
      }
    }

    if (p.state != PrefetchState.ready && p.state != PrefetchState.failed) {
      mirror();
      p.addListener(mirror);
      try {
        await p.done;
      } finally {
        p.removeListener(mirror);
      }
    }
    if (_disposed || _closing) throw const _Stop();
    p.handOff();
    _prepared = p.prepared;
    _objectKey = p.objectKey;
  }

  Future<PreparedMedia> _prepare() async {
    _set(() {
      _phase = HdPostPhase.preparing;
      _stage = PrepareStage.reading;
      _prepareProgress = 0;
    });
    while (true) {
      try {
        return await _preparer.prepare(
          current,
          onProgress: (stage, progress) => _set(() {
            _stage = stage;
            _prepareProgress = progress;
            _shrinking = _preparer.shrinking;
          }),
        );
      } on HdPrepareException catch (e) {
        if (_disposed) throw const _Stop();
        if (!await _fail(e.message)) throw const _Stop();
        _set(() => _phase = HdPostPhase.preparing);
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
    _set(() => _phase = HdPostPhase.connect);
    if (!_reconnecting) unawaited(_loadLink());

    final connected = await _awaitDecision();
    if (!connected) throw const _Stop();

    if (_firstConnect) {
      _set(() => _phase = HdPostPhase.connected);
      unawaited(ConnectionReminderService.instance.askPermissionOnce());
      if (!await _awaitDecision()) throw const _Stop();
    }
  }

  /// How many times /v1/send answered AD_REQUIRED for the current item.
  int _adRequiredRetries = 0;

  /// [afterAdRequired]: /v1/send just answered AD_REQUIRED. The fresh quota
  /// wins: if it says this account can post (always so for Pro with posts
  /// left), the send is retried instead of showing an ad. An ad is offered
  /// only when the quota itself says "watch an ad", and never to Pro.
  Future<void> _ensureQuota({bool afterAdRequired = false}) async {
    Quota quota;
    try {
      quota = await HdGate.freshQuota();
    } on ApiException {
      return; // /v1/send re-checks; don't block on a flaky quota call.
    }
    final pro = HdGate.isProAccount(quota);
    var next = quota.next;
    if (afterAdRequired && quota.canPostNow) {
      // First time: likely a race (e.g. Pro switched on a moment ago), so
      // just send again. If the server insists, offer the ad to free users
      // only; a Pro account gets a message instead.
      if (_adRequiredRetries++ == 0) return;
      next = QuotaNext.watchAd;
    }
    if (next == QuotaNext.watchAd && pro) {
      if (!await _fail(HdGate.proAdMessage)) throw const _Stop();
      return;
    }
    switch (next) {
      case QuotaNext.allowance:
      case QuotaNext.bonus:
      case QuotaNext.adReady:
        return;
      case QuotaNext.watchAd:
        RewardedAdService.instance.preload(); // ready by the time they tap Watch ad
        _set(() => _phase = HdPostPhase.unlock);
        if (!await _awaitDecision()) throw const _Stop();
      case QuotaNext.upgrade:
        if (_disposed || !await onRequestPaywall()) throw const _Stop();
      case QuotaNext.limitReached:
        _set(() => _phase = HdPostPhase.limit);
        throw const _Stop();
      case QuotaNext.unavailable:
        _set(() => _phase = HdPostPhase.unavailable);
        throw const _Stop();
    }
  }

  Future<void> _upload() async {
    final prepared = _prepared!;
    _set(() {
      _phase = HdPostPhase.sending;
      _sendStep = SendStep.uploading;
      _uploadSent = 0;
      _uploadTotal = prepared.sizeBytes;
    });
    final ticket = await _backend.api.mediaUploadUrl(
      kind: current.kind,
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
    unawaited(_pending.uploaded(ticket.objectKey));
  }

  Future<SendJob> _send() async {
    _set(() {
      _phase = HdPostPhase.sending;
      _sendStep = SendStep.sending;
    });
    final job = await _backend.api.send(
      kind: current.kind,
      objectKey: _objectKey!,
      caption: current.caption,
    );
    _set(() => _sendStep = job.status == SendStatus.processing ? SendStep.processing : SendStep.sent);
    return job;
  }

  /// Spec §4.5: poll GET /v1/send/{id} every 3 s for up to 60 s. For a run
  /// of clips only the last one is followed to delivery — the earlier ones
  /// are already queued in WhatsApp and holding the run would just slow it.
  /// Polls every 3 s: for up to 5 minutes while the server is still
  /// `processing` the video (a long clip can take a couple of minutes),
  /// then up to 60 s more for WhatsApp delivery.
  Future<void> _track(SendJob job) async {
    final isLast = _index == sources.length - 1;
    if (!isLast) return;
    final processingDeadline = DateTime.now().add(const Duration(minutes: 5));
    DateTime? deliveryDeadline =
        job.status == SendStatus.processing ? null : DateTime.now().add(const Duration(seconds: 60));
    var currentJob = job;
    while (!currentJob.isTerminal && !_disposed) {
      final now = DateTime.now();
      if (deliveryDeadline == null ? now.isAfter(processingDeadline) : now.isAfter(deliveryDeadline)) break;
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        currentJob = await _backend.api.sendStatus(job.id);
      } on ApiException {
        continue;
      }
      if (currentJob.status != SendStatus.processing && deliveryDeadline == null) {
        deliveryDeadline = DateTime.now().add(const Duration(seconds: 60));
      }
      if (currentJob.status == SendStatus.sent || currentJob.status == SendStatus.accepted) {
        _set(() => _sendStep = SendStep.sent);
      }
    }
    if (currentJob.status == SendStatus.failed) {
      _sent.removeLast();
      _objectKey = null; // storage may already be cleaned up; re-upload on retry
      // The server's own reason when it gives one (e.g. "unreadable file",
      // "video too long", "couldn't prepare video").
      final reason = currentJob.error;
      final base = reason == null || reason.isEmpty ? "WhatsApp couldn't deliver this post." : reason;
      final msg = currentJob.refunded ? "$base It wasn't counted, so you can try again." : '$base Please try again.';
      if (!await _fail(msg)) throw const _Stop();
      throw ApiException(status: 0, code: ApiErrorCode.sendFailed, message: msg, details: {'retry': true});
    }
    if (currentJob.inChat) {
      _set(() {
        _sendStep = SendStep.delivered;
        _deliveryConfirmed = true;
      });
    } else {
      _lastJobId = job.id;
    }
  }

  /// Whether WhatsApp confirmed the last post reached the chat. The Ready
  /// screen only says "in your chat" once this is true.
  bool _deliveryConfirmed = false;
  bool get deliveryConfirmed => _deliveryConfirmed;
  String? _lastJobId;

  /// After Ready appears unconfirmed, keep checking quietly (every 5 s, up
  /// to 5 minutes) so the screen can switch to "in your chat".
  Future<void> _watchDelivery() async {
    final id = _lastJobId;
    if (id == null || _deliveryConfirmed) return;
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (!_disposed && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (_disposed) return;
      try {
        final job = await _backend.api.sendStatus(id);
        if (job.inChat) {
          _set(() => _deliveryConfirmed = true);
          // Upgrades an "on its way" notification if the user is still away.
          unawaited(PostNotificationService.instance.ready(inChat: true, noun: _noun));
          return;
        }
        if (job.status == SendStatus.failed) return;
      } on ApiException {
        // Keep trying until the deadline.
      }
    }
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
        await _ensureQuota(afterAdRequired: true);
      case ApiErrorCode.upgradeRequired:
        if (_disposed || !await onRequestPaywall()) throw const _Stop();
      case ApiErrorCode.dailyLimitReached:
        _set(() => _phase = HdPostPhase.limit);
        throw const _Stop();
      case ApiErrorCode.serverHdUnavailable:
        _set(() => _phase = HdPostPhase.unavailable);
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
    unawaited(PostNotificationService.instance.failed(message));
    _set(() {
      _phase = HdPostPhase.failed;
      _failMessage = message;
    });
    return _awaitDecision();
  }

  // ---------------------------------------------------------- connect / wait

  Future<void> _loadLink() async {
    _set(() => _linkLoading = true);
    try {
      final link = await _backend.startLink();
      _set(() => _link = link);
    } on ApiException catch (e) {
      if (!_disposed) onMessage(e.message);
    } finally {
      _set(() => _linkLoading = false);
    }
  }

  Future<({String? url, String text})> _resolveConnectTarget() async {
    if (_reconnecting) {
      final url = _backend.reconnectLink;
      return (
        url: url,
        text: Uri.tryParse(url ?? '')?.queryParameters['text'] ?? 'Hi $kChatName, reconnect me',
      );
    }
    final expired = _link?.expiresAt?.isBefore(DateTime.now()) ?? true;
    if (_link == null || expired) await _loadLink();
    return (
      url: _link?.waLink,
      text: _link?.prefilledText ?? '',
    );
  }

  Future<void> openWhatsApp() async {
    final target = await _resolveConnectTarget();
    if (target.url == null) return;
    final opened = await HdGate.openExternal(target.url!);
    if (!opened) {
      if (!_disposed) onMessage("We couldn't open WhatsApp. Is it installed on this phone?");
      return;
    }
    _set(() {
      _phase = HdPostPhase.waiting;
      _waitFailed = false;
      _waitingForResume = true;
    });
  }

  void returnToConnect() => _set(() => _phase = HdPostPhase.connect);

  /// Spec §3.2/§3.3: poll the session every 2 s for up to 60 s once the
  /// user is back from WhatsApp.
  Future<void> startPolling() async {
    if (_polling) return;
    _polling = true;
    _pollDeadline = DateTime.now().add(const Duration(seconds: 60));
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _set(() {}));
    _set(() => _waitFailed = false);

    final ok = await _backend.pollSession(
      (s) => s.linked && s.windowOpen,
      cancelled: () => _disposed || _phase != HdPostPhase.waiting,
    );
    _ticker?.cancel();
    _polling = false;
    if (_disposed || _phase != HdPostPhase.waiting) return;
    if (ok) {
      resolve(true);
    } else {
      _set(() => _waitFailed = true);
    }
  }

  /// Dev backend: opens WhatsApp with the message typed, like the normal
  /// flow, so pressing Send really opens Meta's 24-hour window (without it
  /// Meta silently drops the HD post). When the user comes back, POST
  /// /dev/inbound with their number stands in for the webhook the dev
  /// backend doesn't receive (spec §11.1), then the session is checked.
  Future<void> devConnect(String phone) async {
    final target = await _resolveConnectTarget();
    if (!_reconnecting && _link == null) return;
    _pendingDevInbound = (phone: phone, text: target.text);
    final opened = target.url != null && await HdGate.openExternal(target.url!);
    if (opened) {
      _set(() {
        _phase = HdPostPhase.waiting;
        _waitFailed = false;
        _waitingForResume = true;
      });
    } else {
      // No WhatsApp here (e.g. an emulator): link on the backend anyway.
      await _completeDevInbound();
    }
  }

  Future<void> _completeDevInbound() async {
    final pending = _pendingDevInbound;
    if (pending == null) return;
    _set(() {
      _phase = HdPostPhase.waiting;
      _waitFailed = false;
    });
    try {
      await _backend.devInbound(phone: pending.phone, text: pending.text);
      _pendingDevInbound = null;
    } on ApiException catch (e) {
      if (!_disposed) onMessage(e.message);
      _set(() => _phase = HdPostPhase.connect);
      return;
    }
    unawaited(startPolling());
  }

  // ------------------------------------------------------------------ unlock

  Future<void> watchAd() async {
    if (_phase == HdPostPhase.unlocking) return; // repeated taps
    _set(() => _phase = HdPostPhase.unlocking);
    final result = await HdGate.unlockWithAd();
    if (_disposed) return;
    switch (result) {
      case AdUnlock.unlocked:
        resolve(true);
      case AdUnlock.pending:
        _set(() => _phase = HdPostPhase.rewardPending);
      case AdUnlock.cancelled:
      case AdUnlock.failed:
      case AdUnlock.notAllowed:
        _set(() => _phase = HdPostPhase.unlock);
        if (!_disposed) onMessage(HdGate.adProblemMessage(result));
    }
  }

  /// An earned reward the server hadn't confirmed yet: ask again, never by
  /// showing another ad.
  Future<void> recheckReward() async {
    if (_rechecking || _phase != HdPostPhase.rewardPending) return;
    _set(() => _rechecking = true);
    final result = await HdGate.recheckReward();
    if (_disposed) return;
    _set(() => _rechecking = false);
    if (result == AdUnlock.unlocked) {
      resolve(true);
    } else if (!_disposed) {
      onMessage('Still waiting for Google to confirm your reward. Try again in a moment.');
    }
  }

  Future<void> goProFromUnlock() async {
    final pro = await onRequestPaywall();
    if (pro && !_disposed) resolve(true);
  }

  Future<void> goProFromLimit() async {
    final pro = await onRequestPaywall();
    if (!pro || _disposed) return;
    // Resume the remaining items with the new allowance.
    onRestartRemaining(sources.sublist(_index));
  }

  void openChat() => HdGate.openExternal(_backend.config!.chatLink);

  Future<void> cancel() async {
    if (_phase == HdPostPhase.preparing) await _preparer.cancel();
    await prefetch?.cancel(); // no-op once handed off
    final abort = _abortUpload;
    if (abort != null && !abort.isCompleted) abort.complete();
    if (_closing) return;
    _closing = true;
    resolve(false);
    if (!_disposed) onCloseFlow();
  }
}
