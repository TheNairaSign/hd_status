import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show RequestAbortedException;

import '../api/api_client.dart';
import '../services/backend.dart';
import 'hd_media.dart';

enum PrefetchState { idle, preparing, uploading, ready, failed }

/// Gets one HD post ready in the background while the user is still on Post
/// confirm (watching the preview, typing a caption): prepares the file, and
/// uploads it too when WhatsApp is already connected. Tapping "Send in HD"
/// then mostly just sends. Uploading doesn't use up a post (only /v1/send
/// does), and an upload that's never sent expires on the server.
///
/// The post flow adopts it with [handOff]; otherwise whoever created it
/// calls [cancel], which stops the work and deletes the temp file.
class HdPrefetch extends ChangeNotifier {
  HdPrefetch(this.source, {HdBackend? backend}) : _backend = backend ?? HdBackend.instance;

  /// Work saved from a post the app stopped in the middle of: already
  /// prepared (and maybe uploaded), so the flow adopts it as finished.
  HdPrefetch.restored(this.source, PreparedMedia this.prepared, {this.objectKey, HdBackend? backend})
      : _backend = backend ?? HdBackend.instance {
    _state = PrefetchState.ready;
    _done.complete();
  }

  final HdPostSource source;
  final HdBackend _backend;

  PrefetchState _state = PrefetchState.idle;
  PrepareStage _stage = PrepareStage.reading;
  double _progress = 0;
  int _uploadSent = 0;
  int _uploadTotal = 0;

  HdMediaPreparer? _preparer;
  Completer<void>? _abortUpload;
  final _done = Completer<void>();
  bool _cancelled = false;
  bool _handedOff = false;

  PreparedMedia? prepared;

  /// Set when the file is already on the server.
  String? objectKey;

  PrefetchState get state => _state;
  PrepareStage get stage => _stage;
  double get progress => _progress;

  /// Re-encoding because the first pass came out over the size limit.
  bool get shrinking => _preparer?.shrinking ?? false;
  int get uploadSent => _uploadSent;
  int get uploadTotal => _uploadTotal;

  /// Completes when the background work stops, successfully or not.
  Future<void> get done => _done.future;

  void _set(VoidCallback fn) {
    if (_cancelled) return;
    fn();
    notifyListeners();
  }

  Future<void> start() async {
    final config = _backend.config;
    if (_state != PrefetchState.idle || config == null) {
      if (!_done.isCompleted) _done.complete();
      return;
    }
    try {
      _set(() => _state = PrefetchState.preparing);
      final preparer = _preparer = HdMediaPreparer(config: config);
      final media = await preparer.prepare(
        source,
        onProgress: (stage, p) => _set(() {
          _stage = stage;
          _progress = p;
        }),
      );
      if (_cancelled) return;
      prepared = media;

      // Upload needs a linked number; without one the flow uploads after
      // connecting, using the file prepared here.
      if (_backend.linked) {
        _set(() {
          _state = PrefetchState.uploading;
          _uploadSent = 0;
          _uploadTotal = media.sizeBytes;
        });
        final ticket = await _backend.api.mediaUploadUrl(
          kind: source.kind,
          contentType: media.contentType,
          sizeBytes: media.sizeBytes,
        );
        _abortUpload = Completer<void>();
        await _backend.api.upload(
          ticket,
          File(media.path),
          abortTrigger: _abortUpload!.future,
          onProgress: (sent, total) => _set(() {
            _uploadSent = sent;
            _uploadTotal = total;
          }),
        );
        objectKey = ticket.objectKey;
      }
      _set(() => _state = PrefetchState.ready);
    } on HdPrepareException {
      _set(() => _state = PrefetchState.failed);
    } on ApiException {
      // Prepared but not uploaded: the flow will upload it.
      _set(() => _state = prepared != null ? PrefetchState.ready : PrefetchState.failed);
    } on RequestAbortedException {
      // Cancelled.
    } catch (e) {
      debugPrint('HD prefetch failed: $e');
      _set(() => _state = PrefetchState.failed);
    } finally {
      if (!_done.isCompleted) _done.complete();
    }
  }

  /// The post flow takes over the prepared file and upload; [cancel] no
  /// longer deletes anything.
  void handOff() => _handedOff = true;

  /// Stops any work in progress and deletes the prepared temp file, unless
  /// the flow has taken it over.
  Future<void> cancel() async {
    if (_handedOff || _cancelled) return;
    _cancelled = true;
    await _preparer?.cancel();
    final abort = _abortUpload;
    if (abort != null && !abort.isCompleted) abort.complete();
    final media = prepared;
    // Never delete the user's original (an unchanged upload points at it).
    if (media != null && media.path != source.info.filePath) {
      try {
        File(media.path).deleteSync();
      } catch (_) {}
    }
    if (!_done.isCompleted) _done.complete();
  }
}
