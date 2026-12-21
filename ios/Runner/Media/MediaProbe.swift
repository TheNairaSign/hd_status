import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum MediaError: LocalizedError {
  case notFound(String)
  case unreadable(String)

  var errorDescription: String? {
    switch self {
    case .notFound(let path): return "File not found: \(path)"
    case .unreadable(let what): return what
    }
  }
}

/// Read-only metadata for one file, mirroring MediaProbe.kt: the same map
/// keys, so `MediaInfo.fromProbeResult` reads both platforms alike.
///
/// - `width`/`height` are the stored (unrotated) dimensions and
///   `rotationDegrees` says how to turn them upright, like Android's
///   MediaMetadataRetriever / EXIF values.
/// - `bitrate` is the whole file's average (size × 8 / duration), like
///   Android's METADATA_KEY_BITRATE.
/// - The video thumbnail is upright, as Android's retriever frames are.
enum MediaProbe {
  static func probe(path: String, cacheDir: URL) throws -> [String: Any?] {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else { throw MediaError.notFound(path) }
    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
    let mime = mimeType(for: url)
    if mime?.hasPrefix("video/") == true {
      return try probeVideo(url: url, mime: mime!, size: size, cacheDir: cacheDir)
    }
    return try probeImage(url: url, mime: mime, size: size)
  }

  private static func probeVideo(url: URL, mime: String, size: Int64, cacheDir: URL) throws -> [String: Any?] {
    let asset = AVURLAsset(url: url)
    let seconds = CMTimeGetSeconds(asset.duration)
    guard seconds.isFinite, seconds > 0, let track = asset.tracks(withMediaType: .video).first else {
      throw MediaError.unreadable("Unreadable/unsupported video")
    }
    let natural = track.naturalSize
    let durationMs = Int64((seconds * 1000).rounded())
    return [
      "type": "video",
      "mimeType": mime,
      "width": Int(abs(natural.width).rounded()),
      "height": Int(abs(natural.height).rounded()),
      "durationMs": durationMs,
      "rotationDegrees": rotationDegrees(track.preferredTransform),
      "sizeBytes": size,
      "bitrate": Int((Double(size) * 8 / seconds).rounded()),
      "thumbnailPath": thumbnail(asset: asset, name: url.lastPathComponent, cacheDir: cacheDir),
    ]
  }

  private static func probeImage(url: URL, mime: String?, size: Int64) throws -> [String: Any?] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0
    else { throw MediaError.unreadable("Unreadable/unsupported image") }

    let orientation = props[kCGImagePropertyOrientation] as? UInt32 ?? 1
    // EXIF orientation → clockwise rotation, as Android's ExifInterface
    // mapping does (mirrored variants count as unrotated there too).
    let rotation: Int
    switch orientation {
    case 6: rotation = 90
    case 3: rotation = 180
    case 8: rotation = 270
    default: rotation = 0
    }
    var resolvedMime = mime
    if resolvedMime == nil, let type = CGImageSourceGetType(source) {
      resolvedMime = UTType(type as String)?.preferredMIMEType
    }
    return [
      "type": "image",
      "mimeType": resolvedMime,
      "width": width,
      "height": height,
      "durationMs": nil,
      "rotationDegrees": rotation,
      "sizeBytes": size,
    ]
  }

  /// Clockwise rotation a track's preferred transform applies.
  static func rotationDegrees(_ t: CGAffineTransform) -> Int {
    let degrees = Int((atan2(t.b, t.a) * 180 / .pi).rounded())
    return ((degrees % 360) + 360) % 360
  }

  private static func thumbnail(asset: AVAsset, name: String, cacheDir: URL) -> String? {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 1080, height: 1080)
    let at = CMTime(seconds: min(1, CMTimeGetSeconds(asset.duration) / 2), preferredTimescale: 600)
    guard let image = try? generator.copyCGImage(at: at, actualTime: nil),
          let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
    else { return nil }
    let safe = name.replacingOccurrences(of: "/", with: "_")
    let file = cacheDir.appendingPathComponent("thumb_\(safe)_\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
    do {
      try data.write(to: file)
      return file.path
    } catch {
      return nil
    }
  }

  /// Same extension table as MediaProbe.kt, then the system's own.
  static func mimeType(for url: URL) -> String? {
    switch url.pathExtension.lowercased() {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "webp": return "image/webp"
    case "heic", "heif": return "image/heic"
    case "mp4": return "video/mp4"
    case "mov": return "video/quicktime"
    case "m4v": return "video/x-m4v"
    case "webm": return "video/webm"
    case "3gp": return "video/3gpp"
    case "mkv": return "video/x-matroska"
    default: return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
    }
  }
}

/// Evenly spaced real frames across a video for the trim screen's strip,
/// mirroring FilmstripExtractor.kt (centre of each slice, JPEG 70%).
enum Filmstrip {
  static func frames(path: String, count: Int, cacheDir: URL) -> [String] {
    guard count > 0 else { return [] }
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let seconds = CMTimeGetSeconds(asset.duration)
    guard seconds.isFinite, seconds > 0 else { return [] }
    let dir = cacheDir.appendingPathComponent("filmstrip", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 320, height: 320)
    // Nearest sync frame is fine for a strip and much faster.
    generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
    generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)

    let callId = Int(Date().timeIntervalSince1970 * 1000)
    let slice = seconds / Double(count)
    var paths: [String] = []
    for i in 0..<count {
      let at = CMTime(seconds: slice * Double(i) + slice / 2, preferredTimescale: 600)
      guard let image = try? generator.copyCGImage(at: at, actualTime: nil),
            let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.7)
      else { continue }
      let file = dir.appendingPathComponent("frame_\(callId)_\(i).jpg")
      if (try? data.write(to: file)) != nil { paths.append(file.path) }
    }
    return paths
  }
}
