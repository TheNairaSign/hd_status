import Flutter
import UIKit

/// iPhone side of "Share to HD Status", on the same channel as Android
/// (`com.example.hd_status/incoming_share`):
///
/// - `takePending` (Dart → native): the files shared since last time, once.
/// - `shared` (native → Dart): sent when the app comes to the front with new
///   files, e.g. after the Share Extension opened it.
///
/// The Share Extension (ios/ShareExtension) copies files into the App
/// Group's `incoming/` folder and lists them in `pending.json`. Taking them
/// moves each file to `Caches/incoming/` (cleaned by the app's 24-hour temp
/// cleanup, like Android's cacheDir/incoming) and clears the list, so each
/// share is delivered exactly once whichever path reads it first.
final class IncomingSharePlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private let lock = NSLock()

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.example.hd_status/incoming_share", binaryMessenger: registrar.messenger())
    let plugin = IncomingSharePlugin(channel: channel)
    channel.setMethodCallHandler(plugin.handleCall)
    NotificationCenter.default.addObserver(
      plugin,
      selector: #selector(didBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  private func handleCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "takePending" else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let files = take()
      DispatchQueue.main.async { result(files) }
    }
  }

  @objc private func didBecomeActive() {
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let files = take()
      guard !files.isEmpty else { return }
      DispatchQueue.main.async { [self] in channel.invokeMethod("shared", arguments: files) }
    }
  }

  /// Moves the pending files out of the App Group and returns
  /// `[{path, name, mimeType}]`, as Android's IncomingShare.copyAll does.
  private func take() -> [[String: String]] {
    lock.lock(); defer { lock.unlock() }
    guard let groupId = Bundle.main.object(forInfoDictionaryKey: "HDAppGroup") as? String,
          let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
    else { return [] }
    let inbox = container.appendingPathComponent("incoming", isDirectory: true)
    let manifest = inbox.appendingPathComponent("pending.json")
    guard let data = try? Data(contentsOf: manifest),
          let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: String]]
    else { return [] }
    try? FileManager.default.removeItem(at: manifest)

    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let dest = caches.appendingPathComponent("incoming", isDirectory: true)
    try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

    var files: [[String: String]] = []
    for entry in entries {
      guard let file = entry["file"], !file.contains("/") else { continue }
      let from = inbox.appendingPathComponent(file)
      let to = dest.appendingPathComponent(file)
      try? FileManager.default.removeItem(at: to)
      guard (try? FileManager.default.moveItem(at: from, to: to)) != nil else { continue }
      files.append(["path": to.path, "name": entry["name"] ?? file, "mimeType": entry["mimeType"] ?? ""])
    }
    return files
  }
}
