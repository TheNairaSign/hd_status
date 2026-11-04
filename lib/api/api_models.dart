/// Response models for the Mobile API spec (v1.0, 7 Oct 2026). Field names
/// mirror the JSON exactly; parsing is lenient (missing optional fields fall
/// back to safe defaults) so an additive backend change never crashes the app.
library;

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
int _int(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<dynamic> _list(Object? v) => v is List ? v : const [];

class RegisterResult {
  RegisterResult.fromJson(Map<String, dynamic> j)
      : installId = j['installId'] as String,
        token = j['token'] as String;

  final String installId;
  final String token;
}

class MediaLimit {
  MediaLimit.fromJson(Map<String, dynamic> j)
      : maxBytes = _int(j['maxBytes']),
        targetBytes = j['targetBytes'] is num ? _int(j['targetBytes']) : null,
        contentTypes = _list(j['contentTypes']).cast<String>();

  const MediaLimit({required this.maxBytes, required this.contentTypes, this.targetBytes});

  /// Upload limit. Since the server-side encode it's 32 MiB for video; the
  /// 16 MB Cloud API cap only applies to what the server sends Meta.
  final int maxBytes;

  /// Size the app should aim for (~31 MB). Present only on servers that do
  /// the final encode themselves; absent means the older 15.5 MB behaviour.
  final int? targetBytes;
  final List<String> contentTypes;

  /// True when the server makes the final file (so the app may upload
  /// originals and needn't meet the Cloud API format itself).
  bool get serverEncodes => targetBytes != null;
}

class PageRef {
  PageRef.fromJson(Map<String, dynamic> j)
      : version = _int(j['version']),
        url = j['url'] as String?;

  final int version;
  final String? url;
}

class RemoteConfig {
  RemoteConfig.fromJson(Map<String, dynamic> j)
      : botNumber = j['botNumber'] as String? ?? '',
        minVersionAndroid = _map(j['app'])['minVersionAndroid'] as String? ?? '0.0.0',
        minVersionIos = _map(j['app'])['minVersionIos'] as String? ?? '0.0.0',
        maintenanceMode = _map(j['app'])['maintenanceMode'] == true,
        announcement = _map(j['app'])['announcement'] as String?,
        market = j['market'] as String?,
        offeringId = j['offeringId'] as String? ?? 'default',
        serverHdEnabled = j['serverHdEnabled'] != false,
        videoLimit = j['mediaLimits'] is Map && _map(j['mediaLimits'])['video'] is Map
            ? MediaLimit.fromJson(_map(_map(j['mediaLimits'])['video']))
            : const MediaLimit(maxBytes: 16 * 1024 * 1024, contentTypes: ['video/mp4', 'video/3gpp']),
        imageLimit = j['mediaLimits'] is Map && _map(j['mediaLimits'])['image'] is Map
            ? MediaLimit.fromJson(_map(_map(j['mediaLimits'])['image']))
            : const MediaLimit(maxBytes: 5 * 1024 * 1024, contentTypes: ['image/jpeg', 'image/png']),
        pages = _map(j['pages']).map((k, v) => MapEntry(k, PageRef.fromJson(_map(v))));

  final String botNumber;
  final String minVersionAndroid;
  final String minVersionIos;
  final bool maintenanceMode;
  final String? announcement;
  final String? market;
  final String offeringId;
  final bool serverHdEnabled;
  final MediaLimit videoLimit;
  final MediaLimit imageLimit;
  final Map<String, PageRef> pages;

  String get chatLink => 'https://wa.me/$botNumber';
}

class ProStatus {
  ProStatus.fromJson(Map<String, dynamic> j)
      : active = j['active'] == true,
        until = _date(j['until']),
        permanent = j['permanent'] == true,
        sources = _list(j['sources']).cast<String>();

  const ProStatus.none()
      : active = false,
        until = null,
        permanent = false,
        sources = const [];

  final bool active;
  final DateTime? until;
  final bool permanent;

  /// e.g. `store`, `promoter`, `admin_grant`.
  final List<String> sources;

  /// Spec §3.1: Pro granted outside the store while a store subscription is
  /// also active — tell the user they can cancel the store subscription.
  bool get hasNonStoreGrant => sources.contains('promoter') || sources.contains('admin_grant');
  bool get hasStoreSource => sources.any((s) => s != 'promoter' && s != 'admin_grant');
}

class WaUser {
  WaUser.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        phone = j['phone'] as String? ?? '',
        country = j['country'] as String?,
        status = j['status'] as String? ?? 'active',
        windowExpiresAt = _date(j['windowExpiresAt']),
        windowOpen = j['windowOpen'] == true,
        pro = j['pro'] is Map ? ProStatus.fromJson(_map(j['pro'])) : const ProStatus.none(),
        promoterCode = _map(j['promoter'])['code'] as String?,
        referred = j['referred'] == true;

  final String id;

  /// Already masked by the server, e.g. "+234802 ••• 5168".
  final String phone;
  final String? country;
  final String status;
  final DateTime? windowExpiresAt;
  final bool windowOpen;
  final ProStatus pro;
  final String? promoterCode;
  final bool referred;

  Duration get windowRemaining {
    final at = windowExpiresAt;
    if (at == null || !windowOpen) return Duration.zero;
    final left = at.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}

class Session {
  Session.fromJson(Map<String, dynamic> j)
      : linked = j['linked'] == true,
        user = j['user'] is Map ? WaUser.fromJson(_map(j['user'])) : null,
        reconnectLink = j['reconnectLink'] as String?;

  const Session.unlinked()
      : linked = false,
        user = null,
        reconnectLink = null;

  final bool linked;
  final WaUser? user;
  final String? reconnectLink;

  bool get windowOpen => user?.windowOpen ?? false;
  bool get isPro => user?.pro.active ?? false;
}

class LinkStart {
  LinkStart.fromJson(Map<String, dynamic> j)
      : code = j['code'] as String,
        expiresAt = _date(j['expiresAt']),
        waLink = j['waLink'] as String;

  final String code;
  final DateTime? expiresAt;
  final String waLink;

  /// The pre-filled message, recovered from the wa.me link's `text` param,
  /// for the Connect screen's chat preview.
  String get prefilledText => Uri.tryParse(waLink)?.queryParameters['text'] ?? code;
}

/// Spec §4.1 `next` values — what the Post button does.
enum QuotaNext { allowance, bonus, adReady, watchAd, upgrade, limitReached, unavailable }

QuotaNext _next(Object? v) => switch (v) {
      'allowance' => QuotaNext.allowance,
      'bonus' => QuotaNext.bonus,
      'ad_ready' => QuotaNext.adReady,
      'watch_ad' => QuotaNext.watchAd,
      'upgrade' => QuotaNext.upgrade,
      'limit_reached' => QuotaNext.limitReached,
      _ => QuotaNext.unavailable,
    };

class Quota {
  Quota.fromJson(Map<String, dynamic> j)
      : plan = j['plan'] as String? ?? 'free',
        market = j['market'] as String?,
        serverHdEnabled = j['serverHdEnabled'] != false,
        dailyAllowance = _int(j['dailyAllowance']),
        allowanceUsed = _int(j['allowanceUsed']),
        allowanceRemaining = _int(j['allowanceRemaining']),
        bonusCredits = _int(j['bonusCredits']),
        adsEnabled = _map(j['ads'])['enabled'] == true,
        adDailyCap = _map(j['ads'])['dailyCap'] is num ? _int(_map(j['ads'])['dailyCap']) : null,
        adsUsedToday = _int(_map(j['ads'])['usedToday']),
        availableRewards = _int(_map(j['ads'])['availableRewards']),
        next = _next(j['next']);

  final String plan;
  final String? market;
  final bool serverHdEnabled;
  final int dailyAllowance;
  final int allowanceUsed;
  final int allowanceRemaining;
  final int bonusCredits;
  final bool adsEnabled;
  final int? adDailyCap;
  final int adsUsedToday;
  final int availableRewards;
  final QuotaNext next;

  bool get isPro => plan != 'free';

  /// Posts usable right now without watching an ad or paying.
  int get postsAvailable => allowanceRemaining + bonusCredits + availableRewards;

  bool get canPostNow =>
      next == QuotaNext.allowance || next == QuotaNext.bonus || next == QuotaNext.adReady;
}

class UploadTicket {
  UploadTicket.fromJson(Map<String, dynamic> j)
      : objectKey = j['objectKey'] as String,
        uploadUrl = j['uploadUrl'] as String,
        method = j['method'] as String? ?? 'PUT',
        headers = _map(j['headers']).map((k, v) => MapEntry(k, '$v')),
        expiresInSec = _int(j['expiresInSec'], 900);

  final String objectKey;
  final String uploadUrl;
  final String method;
  final Map<String, String> headers;
  final int expiresInSec;
}

/// `processing`: the server is still preparing the video (it can take a
/// couple of minutes for a long clip) before handing it to Meta.
enum SendStatus { processing, accepted, sent, delivered, read, failed, unknown }

SendStatus _sendStatus(Object? v) => switch (v) {
      'processing' => SendStatus.processing,
      'accepted' => SendStatus.accepted,
      'sent' => SendStatus.sent,
      'delivered' => SendStatus.delivered,
      'read' => SendStatus.read,
      'failed' => SendStatus.failed,
      _ => SendStatus.unknown,
    };

class SendJob {
  SendJob.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        status = _sendStatus(j['status']),
        kind = j['kind'] as String? ?? 'video',
        createdAt = _date(j['createdAt']),
        refunded = j['refunded'] == true,
        error = j['error'] is Map
            ? (_map(j['error'])['message'] as String? ?? _map(j['error'])['code'] as String?)
            : j['error'] as String?;

  final String id;
  final SendStatus status;
  final String kind;
  final DateTime? createdAt;
  final bool refunded;
  final String? error;

  bool get inChat => status == SendStatus.delivered || status == SendStatus.read;
  bool get isTerminal => inChat || status == SendStatus.failed;
}

class ReferralResult {
  ReferralResult.fromJson(Map<String, dynamic> j)
      : bonusPosts = _int(j['bonusPosts']),
        promoterName = j['promoterName'] as String?;

  final int bonusPosts;
  final String? promoterName;
}

class FaqItem {
  FaqItem.fromJson(Map<String, dynamic> j)
      : id = '${j['id']}',
        question = j['question'] as String? ?? '',
        answer = j['answer'] as String? ?? '',
        category = j['category'] as String? ?? 'General';

  final String id;
  final String question;
  final String answer;
  final String category;
}

class ContentPage {
  ContentPage.fromJson(Map<String, dynamic> j)
      : slug = j['slug'] as String,
        version = _int(j['version']),
        title = j['title'] as String? ?? '',
        body = j['body'] as String? ?? '',
        publishedAt = _date(j['publishedAt']),
        acceptedVersion = j['acceptedVersion'] is num ? _int(j['acceptedVersion']) : null;

  final String slug;
  final int version;
  final String title;
  final String body;
  final DateTime? publishedAt;
  final int? acceptedVersion;
}

enum FormFieldType { text, textarea, email, select, rating, checkbox }

class FormFieldDef {
  FormFieldDef.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        type = FormFieldType.values.firstWhere((t) => t.name == j['type'], orElse: () => FormFieldType.text),
        label = j['label'] as String? ?? '',
        required = j['required'] == true,
        options = _list(j['options']).cast<String>(),
        maxLength = j['maxLength'] is num ? _int(j['maxLength']) : null;

  final String id;
  final FormFieldType type;
  final String label;
  final bool required;
  final List<String> options;
  final int? maxLength;
}

class FormDef {
  FormDef.fromJson(Map<String, dynamic> j)
      : key = j['key'] as String,
        title = j['title'] as String? ?? '',
        description = j['description'] as String?,
        allowAttachments = j['allowAttachments'] == true,
        fields = _list(j['fields']).map((f) => FormFieldDef.fromJson(_map(f))).toList();

  final String key;
  final String title;
  final String? description;
  final bool allowAttachments;
  final List<FormFieldDef> fields;
}
