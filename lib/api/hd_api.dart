import 'dart:io';

import 'api_client.dart';
import 'api_models.dart';

/// One method per Mobile API spec endpoint. No state, no retries — policy
/// (re-registering on an unknown token, polling) lives in [HdBackend].
class HdApi {
  HdApi(this._client);

  final ApiClient _client;

  ApiClient get client => _client;

  // §2 App start
  Future<RegisterResult> registerInstall({
    required String platform,
    required String appVersion,
    String? deviceModel,
    String? osVersion,
    String? referralCode,
  }) async {
    final json = await _client.post('/v1/installs', auth: false, body: {
      'platform': platform,
      'appVersion': appVersion,
      'deviceModel': ?deviceModel,
      'osVersion': ?osVersion,
      'referralCode': ?referralCode,
    });
    return RegisterResult.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<RemoteConfig> config({String? country}) async {
    final json = await _client.get('/v1/config', query: {'country': ?country});
    return RemoteConfig.fromJson(Map<String, dynamic>.from(json as Map));
  }

  // §3 Connecting WhatsApp
  Future<Session> session() async {
    final json = await _client.get('/v1/session');
    return Session.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<LinkStart> startLink({String? referralCode}) async {
    final json = await _client.post('/v1/link/start', body: {'referralCode': ?referralCode});
    return LinkStart.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<ReferralResult> applyReferral(String code) async {
    final json = await _client.post('/v1/referral/apply', body: {'code': code});
    return ReferralResult.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<void> logout() => _client.post('/v1/logout');

  // §4 Posting
  Future<Quota> quota() async {
    final json = await _client.get('/v1/quota');
    return Quota.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<UploadTicket> mediaUploadUrl({
    required String kind,
    required String contentType,
    required int sizeBytes,
  }) async {
    final json = await _client.post('/v1/media/upload-url', body: {
      'kind': kind,
      'contentType': contentType,
      'sizeBytes': sizeBytes,
    });
    return UploadTicket.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<void> upload(
    UploadTicket ticket,
    File file, {
    void Function(int sent, int total)? onProgress,
    Future<void>? abortTrigger,
  }) {
    return _client.uploadFile(
      url: ticket.uploadUrl,
      method: ticket.method,
      headers: ticket.headers,
      file: file,
      onProgress: onProgress,
      abortTrigger: abortTrigger,
    );
  }

  Future<SendJob> send({required String kind, required String objectKey, String? caption}) async {
    final json = await _client.post('/v1/send', body: {
      'kind': kind,
      'objectKey': objectKey,
      'caption': caption,
    });
    return SendJob.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<SendJob> sendStatus(String id) async {
    final json = await _client.get('/v1/send/$id');
    return SendJob.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<List<SendJob>> sends() async {
    final json = await _client.get('/v1/sends');
    final items = (json as Map)['items'] as List? ?? const [];
    return items.map((e) => SendJob.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  // §7 Content
  Future<List<FaqItem>> faq() async {
    final json = await _client.get('/v1/content/faq');
    final items = (json as Map)['items'] as List? ?? const [];
    return items.map((e) => FaqItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<ContentPage> page(String slug) async {
    final json = await _client.get('/v1/content/pages/$slug');
    return ContentPage.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<void> acceptPage(String slug, int version) =>
      _client.post('/v1/content/pages/$slug/accept', body: {'version': version});

  // §8 Forms
  Future<FormDef> form(String key) async {
    final json = await _client.get('/v1/forms/$key');
    return FormDef.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<UploadTicket> attachmentUploadUrl({required String contentType, required int sizeBytes}) async {
    final json = await _client.post('/v1/forms/attachments/upload-url', body: {
      'contentType': contentType,
      'sizeBytes': sizeBytes,
    });
    return UploadTicket.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<void> submitForm(
    String key, {
    required Map<String, Object?> answers,
    required List<String> attachments,
    required Map<String, Object?> diagnostics,
  }) =>
      _client.post('/v1/forms/$key/submissions', body: {
        'answers': answers,
        'attachments': attachments,
        'diagnostics': diagnostics,
      });

  // §9 Account deletion
  Future<void> deleteMe() => _client.delete('/v1/me');

  // §11 Dev-only routes (debug builds with HD_DEV_ROUTES)
  Future<void> devInbound({required String from, required String text}) =>
      _client.post('/dev/inbound', auth: false, body: {'from': from, 'text': text});

  Future<void> devAdReward() => _client.post('/dev/ad-reward');
}
