import 'package:flutter_test/flutter_test.dart';
import 'package:hd_status/api/api_models.dart';
import 'package:hd_status/hd/hd_media.dart';
import 'package:hd_status/hd/media_types.dart';
import 'package:hd_status/hd/phone_number.dart';
import 'package:hd_status/models/media_info.dart';
import 'package:hd_status/screens/form_screen.dart';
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

    test('stays in the 1080p box for long clips (the server picks the final resolution)', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 1080,
        displayHeight: 1920,
        duration: const Duration(seconds: 60),
        targetBytes: target,
      );
      expect((plan.width, plan.height), (1080, 1920));
    });

    test('never encodes above the source bitrate', () {
      final plan = HdVideoPlan.forSource(
        displayWidth: 1080,
        displayHeight: 1920,
        duration: const Duration(seconds: 11),
        targetBytes: 31000000,
        sourceBitrateBps: 1600000, // a 2.2 MB, 11 s phone clip
      );
      expect(plan.videoKbps, 1600);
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
      expect(plan.videoKbps, 20000);
    });
  });

  test('hdTargetBytes uses the server target when it does the final encode', () {
    expect(
      hdTargetBytes(const MediaLimit(maxBytes: 33554432, targetBytes: 31000000, contentTypes: [])),
      31000000,
    );
  });

  group('canUploadUnchanged', () {
    const serverLimit = MediaLimit(
      maxBytes: 33554432,
      targetBytes: 31000000,
      contentTypes: ['video/mp4', 'video/3gpp', 'video/quicktime', 'video/webm'],
    );
    MediaInfo video({int size = 9000000, int seconds = 24, String mime = 'video/mp4'}) => MediaInfo(
          filePath: '/x/v.mp4',
          fileName: 'v.mp4',
          type: MediaType.video,
          mimeType: mime,
          width: 1080,
          height: 1920,
          duration: Duration(seconds: seconds),
          rotationDegrees: 0,
          sizeBytes: size,
        );

    test('whole, short, small, allowed type → upload as is', () {
      expect(canUploadUnchanged(HdPostSource(info: video()), serverLimit), isTrue);
      expect(canUploadUnchanged(HdPostSource(info: video(mime: 'video/webm')), serverLimit), isTrue);
    });

    test('anything else gets encoded', () {
      expect(canUploadUnchanged(HdPostSource(info: video(size: 40000000)), serverLimit), isFalse);
      expect(canUploadUnchanged(HdPostSource(info: video(seconds: 120)), serverLimit), isFalse);
      expect(canUploadUnchanged(HdPostSource(info: video(mime: 'video/x-matroska')), serverLimit), isFalse);
      final clip = HdPostSource(info: video(), start: Duration.zero, end: const Duration(seconds: 10));
      expect(canUploadUnchanged(clip, serverLimit), isFalse);
    });

    test('never on an older server that sends files to Meta as they are', () {
      const oldLimit = MediaLimit(maxBytes: 16777216, contentTypes: ['video/mp4']);
      expect(canUploadUnchanged(HdPostSource(info: video()), oldLimit), isFalse);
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

    test('send status includes processing', () {
      expect(SendJob.fromJson({'id': 'a', 'status': 'processing'}).status, SendStatus.processing);
      expect(SendJob.fromJson({'id': 'a', 'status': 'processing'}).isTerminal, isFalse);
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

  test('only photos and videos are accepted', () {
    for (final ok in ['a.jpg', 'B.JPEG', 'c.png', 'd.heic', 'e.webp', 'f.mp4', 'g.MOV', 'h.3gp', 'i.mkv']) {
      expect(isPhotoOrVideo('/x/$ok'), isTrue, reason: ok);
    }
    for (final bad in ['app.apk', 'doc.pdf', 'song.mp3', 'notes.txt', 'archive.zip', 'noext', 'trailing.']) {
      expect(isPhotoOrVideo('/x/$bad'), isFalse, reason: bad);
    }
  });

  group('toE164', () {
    test('keeps international numbers', () {
      expect(toE164('+234 803 123 4567'), '+2348031234567');
      expect(toE164('00234 803 123 4567'), '+2348031234567');
      expect(toE164('2348031234567', region: 'NG'), '+2348031234567');
    });

    test('completes local Nigerian numbers from the region', () {
      expect(toE164('0803 123 4567', region: 'NG'), '+2348031234567');
      expect(toE164('08031234567', region: 'ng'), '+2348031234567');
      expect(toE164('8031234567', region: 'NG'), '+2348031234567');
    });

    test('refuses what the server would reject', () {
      expect(toE164('0803 123 4567'), isNull); // local, region unknown
      expect(toE164('0803 123 4567', region: 'ZZ'), isNull);
      expect(toE164('+0803123'), isNull);
      expect(toE164('12345'), isNull);
      expect(toE164(''), isNull);
    });
  });

  group('HdVideoPlan.afterOversize', () {
    const plan = HdVideoPlan(width: 1080, height: 1920, videoKbps: 4842);

    test('first retry only lowers the bitrate', () {
      final next = plan.afterOversize(sizeBytes: 18000000, targetBytes: 15500000, dropResolution: false);
      expect((next.width, next.height), (1080, 1920));
      expect(next.videoKbps, lessThan(plan.videoKbps));
    });

    test('later retries step down a resolution tier, keeping aspect and even sizes', () {
      final p720 = plan.afterOversize(sizeBytes: 16000000, targetBytes: 15500000, dropResolution: true);
      expect((p720.width, p720.height), (720, 1280));
      final p540 = p720.afterOversize(sizeBytes: 16000000, targetBytes: 15500000, dropResolution: true);
      expect((p540.width, p540.height), (540, 960));
      // Already at the lowest tier: resolution stays, bitrate still drops.
      final again = p540.afterOversize(sizeBytes: 16000000, targetBytes: 15500000, dropResolution: true);
      expect((again.width, again.height), (540, 960));
      expect(again.videoKbps, lessThan(p540.videoKbps));
    });

    test('landscape steps down on its short side', () {
      const wide = HdVideoPlan(width: 1920, height: 1080, videoKbps: 4000);
      final next = wide.afterOversize(sizeBytes: 16000000, targetBytes: 15500000, dropResolution: true);
      expect((next.width, next.height), (1280, 720));
    });
  });

  test('form answers leave out unanswered optional fields', () {
    expect(
      compactAnswers({
        'category': 'Payments / Pro',
        'what_happened': 'Hello',
        'steps': null,
        'email': '  ',
        'rating': null,
        'consent': false,
      }),
      {'category': 'Payments / Pro', 'what_happened': 'Hello', 'consent': false},
    );
  });
}
