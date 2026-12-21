import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prepares a photo for the WhatsApp Cloud API, mirroring
/// CloudImagePreparer.kt: JPEG only, at most `maxBytes`, orientation baked
/// into the pixels, original resolution kept wherever the limit allows.
///
/// 1. An upright JPEG already small enough is copied without re-encoding,
///    with its location (GPS) metadata dropped.
/// 2. Otherwise re-encode at native resolution, quality 90 → 85 → 80.
/// 3. Still too big: cap the long side at 4096 px, then step down by 15%
///    until it fits (never below 1080 px).
/// Re-encoded JPEGs carry no metadata at all.
enum CloudImagePreparer {
  private static let specLongSide = 4096
  private static let decodeCeiling = 8192 // memory guard for 50 MP+ sources
  private static let qualities: [CGFloat] = [0.90, 0.85, 0.80]

  static func prepare(inputPath: String, outputPath: String, maxBytes: Int64) throws -> [String: Any] {
    let input = URL(fileURLWithPath: inputPath)
    let output = URL(fileURLWithPath: outputPath)
    guard FileManager.default.fileExists(atPath: inputPath) else { throw MediaError.notFound(inputPath) }
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: output)

    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0
    else { throw MediaError.unreadable("Unreadable or unsupported image") }

    let orientation = props[kCGImagePropertyOrientation] as? UInt32 ?? 1
    let isJpeg = (CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier
    let inputSize = (try? FileManager.default.attributesOfItem(atPath: inputPath)[.size] as? NSNumber)?.int64Value ?? .max

    if isJpeg && orientation == 1 && inputSize <= maxBytes, copyWithoutLocation(source, to: output) {
      if fileSize(output) <= maxBytes {
        return result(output, width, height, reencoded: false)
      }
      try? FileManager.default.removeItem(at: output)
    }

    guard var image = decodeUpright(source, longSide: max(width, height)) else {
      throw MediaError.unreadable("Unreadable or unsupported image")
    }
    if let data = encodeWithin(image, maxBytes: maxBytes) {
      try data.write(to: output)
      return result(output, image.width, image.height, reencoded: true)
    }

    var longSide = min(specLongSide, max(image.width, image.height))
    while longSide >= 1080 {
      if let scaled = scale(image, toLongSide: longSide) { image = scaled }
      if let data = encodeWithin(image, maxBytes: maxBytes) {
        try data.write(to: output)
        return result(output, image.width, image.height, reencoded: true)
      }
      longSide = Int((Double(longSide) * 0.85).rounded())
    }
    throw MediaError.unreadable("Couldn't fit this photo under the size limit")
  }

  /// Lossless copy of the JPEG with GPS metadata excluded.
  private static func copyWithoutLocation(_ source: CGImageSource, to output: URL) -> Bool {
    guard let type = CGImageSourceGetType(source),
          let dest = CGImageDestinationCreateWithURL(output as CFURL, type, 1, nil)
    else { return false }
    let options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
    var error: Unmanaged<CFError>?
    let ok = CGImageDestinationCopyImageSource(dest, source, options as CFDictionary, &error)
    return ok
  }

  /// Decodes with the orientation (including mirroring) applied, capped at
  /// the decode ceiling, and flattened onto white (JPEG has no alpha).
  private static func decodeUpright(_ source: CGImageSource, longSide: Int) -> CGImage? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: min(longSide, decodeCeiling),
    ]
    guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return draw(decoded, width: decoded.width, height: decoded.height)
  }

  private static func scale(_ image: CGImage, toLongSide longSide: Int) -> CGImage? {
    let current = max(image.width, image.height)
    guard current > longSide else { return nil }
    let s = Double(longSide) / Double(current)
    return draw(image, width: Int((Double(image.width) * s).rounded()), height: Int((Double(image.height) * s).rounded()))
  }

  /// Opaque sRGB redraw on white at the given size.
  private static func draw(_ image: CGImage, width: Int, height: Int) -> CGImage? {
    guard let context = CGContext(
      data: nil,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .high
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }

  private static func encodeWithin(_ image: CGImage, maxBytes: Int64) -> Data? {
    for q in qualities {
      let data = NSMutableData()
      guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
      guard CGImageDestinationFinalize(dest) else { continue }
      if Int64(data.length) <= maxBytes { return data as Data }
    }
    return nil
  }

  private static func fileSize(_ url: URL) -> Int64 {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? .max
  }

  private static func result(_ url: URL, _ width: Int, _ height: Int, reencoded: Bool) -> [String: Any] {
    ["path": url.path, "width": width, "height": height, "sizeBytes": fileSize(url), "reencoded": reencoded]
  }
}
