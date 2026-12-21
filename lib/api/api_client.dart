import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../brand.dart';
import 'api_log.dart';

/// Error codes from the Mobile API spec §1. The app branches on these; the
/// server's `message` is what the user sees when nothing more specific fits.
class ApiErrorCode {
  const ApiErrorCode._();

  static const validation = 'VALIDATION_ERROR';
  static const mediaTooLarge = 'MEDIA_TOO_LARGE';
  static const mediaNotFound = 'MEDIA_NOT_FOUND';
  static const unauthorized = 'UNAUTHORIZED';
  static const adRequired = 'AD_REQUIRED';
  static const upgradeRequired = 'UPGRADE_REQUIRED';
  static const dailyLimitReached = 'DAILY_LIMIT_REACHED';
  static const userBlocked = 'USER_BLOCKED';
  static const serverHdUnavailable = 'SERVER_HD_UNAVAILABLE';
  static const windowExpired = 'WINDOW_EXPIRED';
  static const sendFailed = 'SEND_FAILED';
  static const maintenance = 'MAINTENANCE';

  // Synthesised client-side — never sent by the server.
  static const rateLimited = 'RATE_LIMITED';
  static const network = 'NETWORK';
  static const unknown = 'UNKNOWN';
}

class ApiException implements Exception {
  const ApiException({required this.status, required this.code, required this.message, this.details});

  /// HTTP status, or 0 when the request never got a response.
  final int status;
  final String code;
  final String message;
  final Object? details;

  bool get isNetwork => code == ApiErrorCode.network;

  /// `details.reconnectLink` on WINDOW_EXPIRED (spec §1).
  String? get reconnectLink {
    final d = details;
    if (d is Map && d['reconnectLink'] is String) return d['reconnectLink'] as String;
    return null;
  }

  @override
  String toString() => 'ApiException($status $code: $message)';
}

/// Thin JSON-over-HTTP wrapper: bearer auth, the spec's error envelope,
/// and a uniform [ApiException] for network failures and timeouts.
class ApiClient {
  ApiClient({required this.baseUrl, required this.tokenProvider, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;
  final Future<String?> Function() tokenProvider;
  final http.Client _client;

  static const _timeout = Duration(seconds: 20);

  Future<dynamic> get(String path, {Map<String, String>? query, bool auth = true}) =>
      _send('GET', path, query: query, auth: auth);

  Future<dynamic> post(String path, {Object? body, bool auth = true}) =>
      _send('POST', path, body: body, auth: auth);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = http.Request(method, uri)..headers['Accept'] = 'application/json';
    if (auth) {
      final token = await tokenProvider();
      if (token != null) request.headers['Authorization'] = 'Bearer $token';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final started = DateTime.now();
    final logPath = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final requestBody = body == null ? null : ApiLog.clip(request.body);

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request).timeout(_timeout));
    } catch (e) {
      ApiLog.instance.record(ApiLogEntry(
        at: started,
        method: method,
        path: logPath,
        status: 0,
        duration: DateTime.now().difference(started),
        requestBody: requestBody,
        error: e.runtimeType.toString(),
      ));
      if (e is TimeoutException || e is SocketException || e is http.ClientException || e is HandshakeException) {
        throw _networkError();
      }
      rethrow;
    }

    ApiLog.instance.record(ApiLogEntry(
      at: started,
      method: method,
      path: logPath,
      status: response.statusCode,
      duration: DateTime.now().difference(started),
      requestBody: requestBody,
      responseBody: ApiLog.clip(response.body),
    ));

    final decoded = response.body.isEmpty ? null : _tryDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) return decoded;
    throw _errorFrom(response.statusCode, decoded);
  }

  static ApiException _networkError() => const ApiException(
        status: 0,
        code: ApiErrorCode.network,
        message: "Can't reach $kAppName. Check your connection and try again.",
      );

  static Object? _tryDecode(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  static ApiException _errorFrom(int status, Object? decoded) {
    if (decoded is Map && decoded['error'] is Map) {
      final e = decoded['error'] as Map;
      final code = e['code'] as String? ?? ApiErrorCode.unknown;
      var message = e['message'] as String? ?? 'Something went wrong. Please try again.';
      // VALIDATION_ERROR's own message is just "Invalid request"; the useful
      // part ("Use international format, e.g. +234…") is in details.
      final details = e['details'];
      if (code == ApiErrorCode.validation && details is List) {
        final reasons = details
            .whereType<Map>()
            .map((d) => d['message'])
            .whereType<String>()
            .where((m) => m.isNotEmpty)
            .toList();
        if (reasons.isNotEmpty) message = reasons.join(' ');
      }
      return ApiException(status: status, code: code, message: message, details: details);
    }
    if (status == 429) {
      // The spec's 429 has no code — synthesise one so callers can branch.
      return const ApiException(
        status: 429,
        code: ApiErrorCode.rateLimited,
        message: "You're going a little fast. Try again in a moment.",
      );
    }
    return ApiException(status: status, code: ApiErrorCode.unknown, message: 'Something went wrong. Please try again.');
  }

  /// PUTs [file] to a presigned URL with exactly the headers the server
  /// signed (spec §4.4 — Content-Length is part of the signature, so it's
  /// set from the real file length, never guessed). Reports bytes handed to
  /// the socket as [onProgress].
  Future<void> uploadFile({
    required String url,
    required String method,
    required Map<String, String> headers,
    required File file,
    void Function(int sent, int total)? onProgress,
    Future<void>? abortTrigger,
  }) async {
    final total = await file.length();
    final started = DateTime.now();
    final request = http.AbortableStreamedRequest(method, Uri.parse(url), abortTrigger: abortTrigger)
      ..contentLength = total;
    headers.forEach((name, value) {
      // contentLength above already emits Content-Length; setting it twice
      // can make dart:io reject the request.
      if (name.toLowerCase() != 'content-length') request.headers[name] = value;
    });

    var sent = 0;
    final pump = file.openRead().listen(
      (chunk) {
        request.sink.add(chunk);
        sent += chunk.length;
        onProgress?.call(sent, total);
      },
      onDone: () => request.sink.close(),
      onError: (Object e) => request.sink.addError(e),
      cancelOnError: true,
    );

    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(const Duration(minutes: 5));
    } on TimeoutException {
      await pump.cancel();
      throw _networkError();
    } on http.RequestAbortedException {
      await pump.cancel();
      rethrow;
    } on SocketException {
      await pump.cancel();
      throw _networkError();
    } on http.ClientException {
      await pump.cancel();
      throw _networkError();
    }
    final uploadBody = await response.stream.bytesToString();
    ApiLog.instance.record(ApiLogEntry(
      at: started,
      method: method,
      path: 'upload → ${Uri.parse(url).host} ($total bytes)',
      status: response.statusCode,
      duration: DateTime.now().difference(started),
      responseBody: ApiLog.clip(uploadBody),
    ));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        status: response.statusCode,
        code: ApiErrorCode.unknown,
        message: "The upload didn't go through. Please try again.",
      );
    }
  }
}
