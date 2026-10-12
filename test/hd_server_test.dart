import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/api/api_models.dart';
import 'package:hd_status/hd/hd_media.dart';
import 'package:hd_status/services/backend.dart';

void main() {
  group('HdVideoPlan', () {
    const target = 15500000;

    test('follows the spec budget: (15.5 × 8000 / s) − 128, with 2% container margin', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 1080,
        displayHeight: 1920,
        duration: const Duration(seconds: 30),
        targetBytes: target,
      );
      // 15.5e6*8/1000/30 = 4133 kbps total; ×0.98 = 4050; −128 = 3922.
      expect(plan.videoKbps, 3922);
      expect((plan.width, plan.height), (1080, 1920));
    });

    test('drops to 720p when the budget is below the 1080p floor (60 s clip)', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 1080,
        displayHeight: 1920,
        duration: const Duration(seconds: 60),
        targetBytes: target,
      );
      expect(plan.videoKbps, lessThan(2500));
      expect((plan.width, plan.height), (720, 1280));
    });

    test('never upscales a small source', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 480,
        displayHeight: 854,
        duration: const Duration(seconds: 15),
        targetBytes: target,
      );
      expect((plan.width, plan.height), (480, 854));
    });

    test('fits a landscape 4K source into a landscape box with even dimensions', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 3840,
        displayHeight: 2160,
        duration: const Duration(seconds: 15),
        targetBytes: target,
      );
      expect((plan.width, plan.height), (1920, 1080));
      expect(plan.width.isEven && plan.height.isEven, isTrue);
    });

    test('caps the bitrate for very short clips', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 1080,
        displayHeight: 1920,
        duration: const Duration(seconds: 2),
        targetBytes: target,
      );
      expect(plan.videoKbps, 12000);
    });
  });

  test('hdTargetBytes stays under both 15.5 MB and the server limit', () {
    expect(hdTargetBytes(const MediaLimit(maxBytes: 16777216, contentTypes: [])), 15500000);
    expect(hdTargetBytes(const MediaLimit(maxBytes: 10000000, contentTypes: [])), 9700000);
  });

  test('compareVersions', () {
    expect(compareVersions('1.0.0', '1.0.0'), 0);
    expect(compareVersions('1.0.9', '1.0.10'), lessThan(0));
    expect(compareVersions('1.1', '1.0.5'), greaterThan(0));
    expect(compareVersions('1.0.0+3', '1.0.0'), 0);
  });

  group('API models parse the spec examples', () {
    test('session (linked)', () {
      final s = Session.fromJson({
        'linked': true,
        'user': {
          'id': '6702a1',
          'phone': '+234802 ••• 5168',
          'country': 'NG',
          'status': 'active',
          'windowExpiresAt': '2099-10-08T09:12:00.000Z',
          'windowOpen': true,
          'pro': {'active': true, 'until': '2099-11-06T09:00:00.000Z', 'permanent': false, 'sources': ['promoter', 'store']},
          'promoter': {'code': 'HDS-TOLU'},
          'referred': false,
        },
        'reconnectLink': 'https://wa.me/2348000000000?text=Hi',
      });
      expect(s.linked, isTrue);
      expect(s.isPro, isTrue);
      expect(s.user!.pro.hasNonStoreGrant && s.user!.pro.hasStoreSource, isTrue);
      expect(s.user!.promoterCode, 'HDS-TOLU');
      expect(s.user!.windowRemaining, greaterThan(Duration.zero));
    });

    test('quota next values', () {
      Quota q(String next) => Quota.fromJson({'plan': 'free', 'next': next, 'ads': {'enabled': true}});
      expect(q('allowance').next, QuotaNext.allowance);
      expect(q('ad_ready').canPostNow, isTrue);
      expect(q('watch_ad').next, QuotaNext.watchAd);
      expect(q('limit_reached').canPostNow, isFalse);
      expect(q('something_new').next, QuotaNext.unavailable);
    });

    test('config media limits and pages', () {
      final c = RemoteConfig.fromJson({
        'botNumber': '2348000000000',
        'app': {'minVersionAndroid': '1.0.0', 'maintenanceMode': false, 'announcement': null},
        'offeringId': 'default',
        'serverHdEnabled': true,
        'mediaLimits': {
          'video': {'maxBytes': 16777216, 'contentTypes': ['video/mp4']},
          'image': {'maxBytes': 5242880, 'contentTypes': ['image/jpeg']},
        },
        'pages': {
          'privacy-policy': {'version': 2, 'url': 'https://x/legal/privacy-policy'},
        },
      });
      expect(c.videoLimit.maxBytes, 16777216);
      expect(c.imageLimit.maxBytes, 5242880);
      expect(c.pages['privacy-policy']!.version, 2);
      expect(c.chatLink, 'https://wa.me/2348000000000');
    });

    test('link start exposes the pre-filled message', () {
      final l = LinkStart.fromJson({
        'code': 'LINK-4RTMD3',
        'expiresAt': '2026-10-07T14:52:48.935Z',
        'waLink': 'https://wa.me/2348000000000?text=Connect%20my%20HD%20Status%3A%20LINK-4RTMD3',
      });
      expect(l.prefilledText, 'Connect my HD Status: LINK-4RTMD3');
    });
  });
}
