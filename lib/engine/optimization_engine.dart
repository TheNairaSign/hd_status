import '../models/encoding_plan.dart';
import '../models/media_info.dart';
import 'constants.dart';

/// Pure decision logic, no I/O — passthrough vs. re-encode from a probed
/// [MediaInfo], for the on-device "Share without HD" path.
///
/// Never resizes. WhatsApp's phone app compresses whatever it's handed
/// before posting to Status (the bot-relay plan's Phase 0 finding), so
/// changing resolution here can't improve the result: upscaling adds no
/// real detail, only a bigger file and one more lossy pass. The engine
/// therefore only does what WhatsApp needs to accept the file:
///
///  - passthrough when the file is already a format WhatsApp takes as-is;
///  - otherwise re-encode at the source's own (display) resolution to fix
///    the container/codec or size.
class OptimizationEngine {
  EncodingPlan plan(MediaInfo info) {
    return info.type == MediaType.image ? _planImage(info) : _planVideo(info);
  }

  EncodingPlan _planImage(MediaInfo info) {
    if (info.mimeType == 'image/jpeg') {
      return const EncodingPlan(
        action: EncodingAction.passthrough,
        targetWidth: 0,
        targetHeight: 0,
        targetFps: 0,
        targetVideoKbps: 0,
        reason: 'Ready to share as it is',
      );
    }

    // PNG/HEIC/WebP → JPEG at the same resolution (EXIF rotation baked in).
    return EncodingPlan(
      action: EncodingAction.reencode,
      targetWidth: info.width ?? 0,
      targetHeight: info.height ?? 0,
      targetFps: 0,
      targetVideoKbps: 0,
      reason: 'Converting to a photo WhatsApp accepts',
    );
  }

  EncodingPlan _planVideo(MediaInfo info) {
    final isMp4 = info.mimeType == 'video/mp4';
    final underSizeCeiling = info.sizeBytes <= VideoEncodeProfile.maxSizeBytes;

    if (isMp4 && underSizeCeiling) {
      return const EncodingPlan(
        action: EncodingAction.passthrough,
        targetWidth: 0,
        targetHeight: 0,
        targetFps: 0,
        targetVideoKbps: 0,
        reason: 'Ready to share as it is',
      );
    }

    // The probe reports STORED dimensions plus a separate rotation flag
    // (phone portrait video is often stored landscape with a 90/270 tag).
    // Media3 rotates frames upright before the Presentation effect runs, so
    // the target must be the DISPLAY orientation, or a portrait clip comes
    // out squashed into a landscape frame.
    final swapAxes = info.rotationDegrees % 180 != 0;
    final displayW = (swapAxes ? info.height : info.width) ?? 0;
    final displayH = (swapAxes ? info.width : info.height) ?? 0;

    return EncodingPlan(
      action: EncodingAction.reencode,
      // 0 = no resize effect at all when dimensions are unknown.
      targetWidth: displayW > 0 && displayH > 0 ? _even(displayW) : 0,
      targetHeight: displayW > 0 && displayH > 0 ? _even(displayH) : 0,
      targetFps: VideoEncodeProfile.maxFps,
      targetVideoKbps: VideoEncodeProfile.targetVideoKbps,
      reason: isMp4 ? 'Making the file small enough for WhatsApp' : 'Converting to a video WhatsApp accepts',
    );
  }

  int _even(int v) => v.isOdd ? v - 1 : v;
}
