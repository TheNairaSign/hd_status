import Flutter
import UIKit

/// The iOS side of the HD path's platform channels. Same channel names,
/// methods, arguments and result maps as MainActivity.kt, so the Dart code
/// is shared: media_probe (probe, filmstrip), cloud_media (prepareImage),
/// video_encoder (+ events) and storage (freeBytes).
///
/// Not ported (Android-only, guarded on the Dart side): install referrer,
/// incoming share, and the on-device WhatsApp Status share channel.
final class HdMediaPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let encoder = VideoEncoder()
  private var eventSink: FlutterEventSink?

  private static var cacheDir: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = HdMediaPlugin()
    let messenger = registrar.messenger()

    FlutterMethodChannel(name: "com.example.hd_status/media_probe", binaryMessenger: messenger)
      .setMethodCallHandler(plugin.handleProbe)
    FlutterMethodChannel(name: "com.example.hd_status/cloud_media", binaryMessenger: messenger)
      .setMethodCallHandler(plugin.handleCloudMedia)
    FlutterMethodChannel(name: "com.example.hd_status/video_encoder", binaryMessenger: messenger)
      .setMethodCallHandler(plugin.handleEncoder)
    FlutterEventChannel(name: "com.example.hd_status/video_encoder_events", binaryMessenger: messenger)
      .setStreamHandler(plugin)
    FlutterMethodChannel(name: "com.example.hd_status/storage", binaryMessenger: messenger)
      .setMethodCallHandler(plugin.handleStorage)
  }

  // MARK: - media_probe

  private func handleProbe(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    guard let path = args["filePath"] as? String else {
      result(FlutterError(code: "bad_args", message: "filePath is required", details: nil))
      return
    }
    switch call.method {
    case "probe":
      background(result) {
        do {
          return try MediaProbe.probe(path: path, cacheDir: Self.cacheDir).mapValues { $0 ?? NSNull() }
        } catch {
          return FlutterError(code: "probe_failed", message: error.localizedDescription, details: nil)
        }
      }
    case "filmstrip":
      let count = (args["frameCount"] as? NSNumber)?.intValue ?? 0
      background(result) { Filmstrip.frames(path: path, count: count, cacheDir: Self.cacheDir) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - cloud_media

  private func handleCloudMedia(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "prepareImage" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    let maxBytes = (args["maxBytes"] as? NSNumber)?.int64Value ?? 0
    guard let input = args["inputPath"] as? String, let output = args["outputPath"] as? String, maxBytes > 0 else {
      result(FlutterError(code: "bad_args", message: "inputPath, outputPath and maxBytes are required", details: nil))
      return
    }
    background(result) {
      do {
        return try CloudImagePreparer.prepare(inputPath: input, outputPath: output, maxBytes: maxBytes)
      } catch {
        return FlutterError(code: "prepare_failed", message: error.localizedDescription, details: nil)
      }
    }
  }

  // MARK: - video_encoder

  private func handleEncoder(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startEncode":
      let args = call.arguments as? [String: Any] ?? [:]
      guard let input = args["inputPath"] as? String, let output = args["outputPath"] as? String else {
        result(FlutterError(code: "bad_args", message: "inputPath and outputPath are required", details: nil))
        return
      }
      func int(_ key: String, _ fallback: Int) -> Int { (args[key] as? NSNumber)?.intValue ?? fallback }
      encoder.encode(
        inputPath: input,
        outputPath: output,
        targetWidth: int("targetWidth", 0),
        targetHeight: int("targetHeight", 0),
        targetVideoKbps: int("targetVideoKbps", 0),
        startMs: Int64(int("startMs", -1)),
        endMs: Int64(int("endMs", -1)),
        emit: { [weak self] event in self?.eventSink?(event) }
      )
      // Failures arrive as an error event, as on Android.
      result(nil)
    case "cancelEncode":
      encoder.cancel()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  // MARK: - storage

  private func handleStorage(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "freeBytes" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let values = try? Self.cacheDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    result(NSNumber(value: values?.volumeAvailableCapacityForImportantUsage ?? 0))
  }

  // MARK: - helpers

  /// Runs slow work off the main thread and answers on it.
  private func background(_ result: @escaping FlutterResult, _ work: @escaping () -> Any?) {
    DispatchQueue.global(qos: .userInitiated).async {
      let value = work()
      DispatchQueue.main.async { result(value) }
    }
  }
}
