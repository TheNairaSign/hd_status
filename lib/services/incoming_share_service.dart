import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A photo or video shared into HD Status, already copied to a local file.
class SharedFile {
  const SharedFile({required this.path, required this.name, required this.mimeType});

  final String path;
  final String name;
  final String mimeType;

  static SharedFile? fromMap(Object? m) {
    if (m is! Map) return null;
    final path = m['path'];
    if (path is! String || path.isEmpty) return null;
    return SharedFile(
      path: path,
      name: (m['name'] as String?) ?? path.split('/').last,
      mimeType: (m['mimeType'] as String?) ?? '',
    );
  }
}

/// "Share to HD Status": photos and videos sent from the Gallery/Photos or
/// another app. Android receives them in MainActivity; iPhone through the
/// Share Extension (ios/ShareExtension) and IncomingSharePlugin.swift. A share that launches the app is fetched with
/// [takePending]; one that arrives while it's open comes on [shares].
class IncomingShareService {
  IncomingShareService._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') {
        final files = _parse(call.arguments);
        if (files.isEmpty) return;
        // Nobody listening yet (Welcome or the startup gate is showing):
        // keep it for Home's takePending instead of dropping it.
        if (_controller.hasListener) {
          _controller.add(files);
        } else {
          _queued.addAll(files);
        }
      }
    });
  }

  static final instance = IncomingShareService._();
  static const _channel = MethodChannel('com.example.hd_status/incoming_share');

  final _controller = StreamController<List<SharedFile>>.broadcast();
  final _queued = <SharedFile>[];

  Stream<List<SharedFile>> get shares => _controller.stream;

  /// The files of the share that launched the app, plus any that arrived
  /// before Home was listening; once. Otherwise empty.
  Future<List<SharedFile>> takePending() async {
    final queued = List<SharedFile>.of(_queued);
    _queued.clear();
    final supported = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    if (!supported) return queued;
    try {
      // The launch share first, then later ones; a file shared twice once.
      final all = [..._parse(await _channel.invokeMethod<Object?>('takePending')), ...queued];
      final seen = <String>{};
      return [
        for (final f in all)
          if (seen.add(f.path)) f,
      ];
    } on MissingPluginException {
      return queued;
    } on PlatformException {
      return queued;
    }
  }

  static List<SharedFile> _parse(Object? raw) =>
      raw is List ? raw.map(SharedFile.fromMap).whereType<SharedFile>().toList() : const [];
}
