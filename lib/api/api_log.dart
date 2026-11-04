import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api_config.dart';

/// One request/response pair, for debugging what the backend returns.
class ApiLogEntry {
  ApiLogEntry({
    required this.at,
    required this.method,
    required this.path,
    required this.status,
    required this.duration,
    this.requestBody,
    this.responseBody,
    this.error,
  });

  final DateTime at;
  final String method;

  /// Path (+ query) only. Presigned upload URLs are reduced to their host —
  /// their query string is a credential.
  final String path;

  /// HTTP status, or 0 when no response arrived.
  final int status;
  final Duration duration;
  final String? requestBody;
  final String? responseBody;
  final String? error;

  String get summary =>
      '$method $path → ${status == 0 ? (error ?? 'no response') : status} (${duration.inMilliseconds} ms)';
}

/// Console log of API traffic (`flutter run` output / logcat, prefixed
/// `[HD API]`). On in debug builds and in tester releases built with dev
/// routes; store releases print nothing. The install token is never
/// printed (only bodies). Nothing is shown in the UI.
class ApiLog {
  ApiLog._();
  static final instance = ApiLog._();

  static const _maxBody = 4000;

  static const _enabled = kDebugMode || ApiConfig.devRoutes;

  void record(ApiLogEntry entry) {
    if (!_enabled) return;
    final buffer = StringBuffer('[HD API] ${entry.summary}');
    if (entry.requestBody != null) buffer.write('\n[HD API]   → ${entry.requestBody}');
    if (entry.responseBody != null) {
      for (final line in entry.responseBody!.split('\n')) {
        buffer.write('\n[HD API]   ← $line');
      }
    }
    debugPrint(buffer.toString());
  }

  /// A free-form debug line (e.g. polling progress).
  void note(String message) {
    if (_enabled) debugPrint('[HD API] $message');
  }

  /// Pretty-prints JSON when possible and truncates huge bodies.
  /// JSON keys whose values are credentials: the install token (POST
  /// /v1/installs) and presigned storage URLs (upload-url responses), which
  /// grant access to the file until they expire. Never printed.
  static const _secretKeys = {'token', 'uploadurl', 'authorization', 'url'};

  /// Pretty-prints JSON when possible, redacts credentials, and truncates
  /// huge bodies. Non-JSON bodies are printed only as a length, since they
  /// can't be inspected for secrets.
  static String? clip(String? body) {
    if (body == null || body.isEmpty) return null;
    String out;
    try {
      out = const JsonEncoder.withIndent('  ').convert(_redact(jsonDecode(body)));
    } on FormatException {
      out = '(${body.length} chars, not JSON)';
    }
    return out.length > _maxBody ? '${out.substring(0, _maxBody)}\n… (${out.length - _maxBody} more chars)' : out;
  }

  static Object? _redact(Object? v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          e.key: _secretKeys.contains('${e.key}'.toLowerCase()) && e.value is String
              ? '<redacted>'
              : _redact(e.value),
      };
    }
    if (v is List) return [for (final x in v) _redact(x)];
    return v;
  }
}
