import UIKit
import UniformTypeIdentifiers

/// "Share to TrueRes" on iPhone. Copies the shared photos and videos into
/// the App Group's `incoming/` folder, records them in `incoming/pending.json`
/// and opens TrueRes, which picks them up on the
/// `com.example.hd_status/incoming_share` channel (IncomingSharePlugin.swift),
/// the same way Android's share-in works.
final class ShareViewController: UIViewController {
  private let spinner = UIActivityIndicatorView(style: .large)
  private let label = UILabel()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.92)
    label.text = "Opening TrueRes…"
    label.font = .preferredFont(forTextStyle: .headline)
    label.adjustsFontForContentSizeCategory = true
    let stack = UIStackView(arrangedSubviews: [spinner, label])
    stack.axis = .vertical
    stack.spacing = 12
    stack.alignment = .center
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    spinner.startAnimating()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    collect { [weak self] count in
      guard let self else { return }
      if count == 0 {
        self.finish(message: "Only photos and videos can be sent to TrueRes.")
        return
      }
      self.openApp()
      self.extensionContext?.completeRequest(returningItems: nil)
    }
  }

  // MARK: - Collecting

  private func collect(done: @escaping (Int) -> Void) {
    guard let inbox = SharedInbox() else {
      done(0)
      return
    }
    let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
      .flatMap { $0.attachments ?? [] }
    let group = DispatchGroup()
    let lock = NSLock()
    var files: [(Int, [String: String])] = []

    for (i, provider) in providers.enumerated() {
      let type: UTType
      if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
        type = .movie
      } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        type = .image
      } else {
        continue
      }
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        defer { group.leave() }
        // The URL is only valid inside this callback: copy now.
        if let url, let entry = inbox.store(url, index: i, suggestedName: provider.suggestedName) {
          lock.lock(); files.append((i, entry)); lock.unlock()
        }
      }
    }
    group.notify(queue: .main) {
      let ordered = files.sorted { $0.0 < $1.0 }.map { $0.1 }
      inbox.append(ordered)
      done(ordered.count)
    }
  }

  // MARK: - Finishing

  /// Opens the app through the responder chain: extensions have no
  /// UIApplication.shared, but the hosting app's UIApplication is in it.
  /// `open(_:options:completionHandler:)` is called through the runtime
  /// because extension-safe builds (required) can't reference it directly.
  private func openApp() {
    guard let url = URL(string: "hdstatus://share") else { return }
    let selector = NSSelectorFromString("openURL:options:completionHandler:")
    var responder: UIResponder? = self
    while let current = responder {
      if let app = current as? UIApplication, app.responds(to: selector), let imp = app.method(for: selector) {
        typealias Open = @convention(c) (
          AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?
        ) -> Void
        unsafeBitCast(imp, to: Open.self)(app, selector, url as NSURL, NSDictionary(), nil)
        return
      }
      responder = current.next
    }
  }

  private func finish(message: String) {
    spinner.stopAnimating()
    label.text = message
    label.numberOfLines = 0
    label.textAlignment = .center
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
      self?.extensionContext?.completeRequest(returningItems: nil)
    }
  }
}

/// The App Group folder shared with the app.
private struct SharedInbox {
  let dir: URL
  let manifest: URL

  init?() {
    guard let groupId = Bundle.main.object(forInfoDictionaryKey: "HDAppGroup") as? String,
          let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
    else { return nil }
    dir = container.appendingPathComponent("incoming", isDirectory: true)
    manifest = dir.appendingPathComponent("pending.json")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  }

  /// Copies one shared file in; returns its manifest entry (a file name
  /// relative to `incoming/`, the original name and the MIME type).
  func store(_ url: URL, index: Int, suggestedName: String?) -> [String: String]? {
    let ext = url.pathExtension
    var name = url.lastPathComponent
    if let suggested = suggestedName, !suggested.isEmpty {
      name = (suggested as NSString).pathExtension.isEmpty && !ext.isEmpty ? "\(suggested).\(ext)" : suggested
    }
    let safe = name.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
    let file = "\(Int(Date().timeIntervalSince1970 * 1000))_\(index)_\(safe.prefix(80))"
    do {
      try FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(file))
    } catch {
      return nil
    }
    let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? ""
    return ["file": file, "name": name, "mimeType": mime]
  }

  /// Adds entries to the manifest (keeping any the app hasn't taken yet).
  func append(_ entries: [[String: String]]) {
    guard !entries.isEmpty else { return }
    var all: [[String: String]] = []
    if let data = try? Data(contentsOf: manifest),
       let existing = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] {
      all = existing
    }
    all.append(contentsOf: entries)
    if let data = try? JSONSerialization.data(withJSONObject: all) {
      try? data.write(to: manifest, options: .atomic)
    }
  }
}
