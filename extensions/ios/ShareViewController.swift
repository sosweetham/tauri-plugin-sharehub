//
//  ShareViewController.swift  (tauri-plugin-sharehub — iOS Share Extension template)
//
//  Copy this into your app's Share Extension target. It accepts text / links /
//  images / files, puts a copy of each blob into the shared App Group container under
//  `sharehub/`, adds it to `manifest.json` there, then trampolines into your app via
//  its custom URL scheme (`<scheme>://share`). Your app reads the queue with
//  `getPendingShares()` and the bytes with `readSharedItem(id)`.
//
//  Setup:
//    1. Set `appScheme` below to your app's custom URL scheme.
//    2. Give BOTH this extension and the host app the SAME App Group
//       (`group.<your.bundle.id>`) in their entitlements.
//    3. See extensions/ios/README.md for the Info.plist activation rules.
//

import Foundation
import UIKit
import UniformTypeIdentifiers

class ShareViewController: UIViewController {

  // === Configure for your app ===
  /// Your app's custom URL scheme — the extension opens `<appScheme>://share`.
  private let appScheme = "YOUR_APP_SCHEME"

  private let dirName = "sharehub"
  private let manifestName = "manifest.json"
  private let lockName = "sharehub.lock"

  // Common UTI identifiers.
  private let kImage = "public.image"
  private let kFileURL = "public.file-url"
  private let kURL = "public.url"
  private let kPlainText = "public.plain-text"
  private let kText = "public.text"

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    let spinner = UIActivityIndicatorView(style: .large)
    spinner.center = view.center
    spinner.startAnimating()
    view.addSubview(spinner)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    process()
  }

  // MARK: - App Group container

  private func appGroupIdentifier() -> String? {
    // iOS extensions can't read their own entitlements at runtime (SecTask* is
    // macOS-only), and the extension's bundle id differs from the host app's, so the
    // App Group must be declared explicitly: set `SharehubAppGroup` in THIS extension's
    // Info.plist to the same group as the host app (e.g. `group.com.example.app`).
    Bundle.main.object(forInfoDictionaryKey: "SharehubAppGroup") as? String
  }

  private func container() -> URL? {
    guard let group = appGroupIdentifier() else { return nil }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
  }

  // MARK: - Pipeline

  private func process() {
    guard let container = container() else {
      NSLog("[sharehub] no App Group container: check SharehubAppGroup and the entitlements")
      return finish()
    }

    let providers =
      (extensionContext?.inputItems as? [NSExtensionItem])?
      .flatMap { $0.attachments ?? [] } ?? []

    // By position, because the items finish loading in any order.
    var collected: [Int: [String: Any]] = [:]
    let lock = NSLock()
    let group = DispatchGroup()

    for (index, provider) in providers.enumerated() {
      group.enter()
      handle(provider) { item in
        if let item = item {
          lock.lock()
          collected[index] = item
          lock.unlock()
        }
        group.leave()
      }
    }

    // Not on the main queue, because this may have to wait for the app.
    group.notify(queue: .global(qos: .userInitiated)) {
      self.enqueue(collected.sorted { $0.key < $1.key }.map { $0.value }, in: container)
      DispatchQueue.main.async {
        self.openApp()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.finish() }
      }
    }
  }

  private func handle(
    _ provider: NSItemProvider, completion: @escaping ([String: Any]?) -> Void
  ) {
    if provider.hasItemConformingToTypeIdentifier(kImage) {
      provider.loadItem(forTypeIdentifier: kImage, options: nil) { item, _ in
        completion(self.copyBlob(item, type: self.type(of: provider, .image), kind: "image"))
      }
      return
    }
    if provider.hasItemConformingToTypeIdentifier(kFileURL) {
      provider.loadItem(forTypeIdentifier: kFileURL, options: nil) { item, _ in
        completion(self.copyBlob(item, type: nil, kind: "file"))
      }
      return
    }
    if provider.hasItemConformingToTypeIdentifier(kURL) {
      provider.loadItem(forTypeIdentifier: kURL, options: nil) { item, _ in
        if let url = item as? URL ?? (item as? NSURL) as URL? {
          completion(self.textItem(url.absoluteString, kind: "url"))
        } else {
          completion(nil)
        }
      }
      return
    }
    for textType in [kPlainText, kText] where provider.hasItemConformingToTypeIdentifier(textType) {
      provider.loadItem(forTypeIdentifier: textType, options: nil) { item, _ in
        if let text = item as? String {
          completion(self.textItem(text, kind: "text"))
        } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
          completion(self.textItem(text, kind: "text"))
        } else {
          completion(nil)
        }
      }
      return
    }
    // Videos from Photos, and apps that hand over a document without a file URL.
    if let type = type(of: provider, .data) {
      provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        completion(self.copyBlob(url, type: type, kind: "file"))
      }
      return
    }
    completion(nil)
  }

  /// The provider's own type of a kind, such as `public.png` for `.image`.
  private func type(of provider: NSItemProvider, _ kind: UTType) -> UTType? {
    provider.registeredTypeIdentifiers.lazy.compactMap { UTType($0) }
      .first { $0.conforms(to: kind) }
  }

  // MARK: - Item builders

  private func textItem(_ text: String, kind: String) -> [String: Any] {
    var item: [String: Any] = [
      "id": UUID().uuidString,
      "kind": kind,
      "text": text,
    ]
    if kind == "url" { item["url"] = text }
    return item
  }

  /// Copies an image/file provider payload (URL / Data / UIImage) into this extension's own
  /// temporary folder. `enqueue` moves it on.
  private func copyBlob(_ item: Any?, type: UTType?, kind: String) -> [String: Any]? {
    let id = UUID().uuidString

    func save(name: String, type: UTType?, write: (URL) throws -> Void) -> [String: Any]? {
      let ext = (name as NSString).pathExtension
      let file = ext.isEmpty ? id : "\(id).\(ext)"
      let dest = FileManager.default.temporaryDirectory.appendingPathComponent(file)
      guard (try? write(dest)) != nil else { return nil }
      var saved: [String: Any] = [
        "id": id, "kind": kind, "name": name, "file": file,
        "mimeType": type?.preferredMIMEType ?? "application/octet-stream",
      ]
      if let size = try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize {
        saved["size"] = size
      }
      return saved
    }

    if let url = item as? URL ?? (item as? NSURL) as URL? {
      // A folder has no bytes for readSharedItem to return.
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        NSLog("[sharehub] skipped a folder")
        return nil
      }
      // Copy the file, do not load it: iOS ends an extension that uses much memory, and one
      // video is enough for that.
      return save(
        name: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension) ?? type
      ) { try FileManager.default.copyItem(at: url, to: $0) }
    }
    if let image = item as? UIImage, let data = image.jpegData(compressionQuality: 0.95) {
      return save(name: "\(id).jpg", type: .jpeg) { try data.write(to: $0) }
    }
    if let data = item as? Data {
      let ext = type?.preferredFilenameExtension
      return save(name: ext.map { "\(id).\($0)" } ?? id, type: type) { try data.write(to: $0) }
    }
    return nil
  }

  // MARK: - Queue

  /// Moves the copies into the App Group and adds the items to the manifest, while the app
  /// keeps off both.
  private func enqueue(_ newItems: [[String: Any]], in container: URL) {
    guard !newItems.isEmpty else { return }
    let files = FileManager.default
    let lock = lockQueue(in: container)
    defer { if lock >= 0 { close(lock) } }  // This also unlocks it.

    let dir = container.appendingPathComponent(dirName, isDirectory: true)
    try? files.createDirectory(at: dir, withIntermediateDirectories: true)
    let manifestURL = dir.appendingPathComponent(manifestName)
    var items: [[String: Any]] = []
    if let data = try? Data(contentsOf: manifestURL),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let existing = root["items"] as? [[String: Any]]
    {
      items = existing
    }
    for item in newItems {
      if let file = item["file"] as? String {
        let copy = files.temporaryDirectory.appendingPathComponent(file)
        guard (try? files.moveItem(at: copy, to: dir.appendingPathComponent(file))) != nil
        else { continue }
      }
      items.append(item)
    }
    if let data = try? JSONSerialization.data(withJSONObject: ["items": items]) {
      try? data.write(to: manifestURL, options: .atomic)
    }
  }

  /// The plugin takes the same lock when the app clears items. It holds it for a moment only,
  /// so after two seconds go on without it: that is better than losing the share.
  private func lockQueue(in container: URL) -> Int32 {
    let lock = open(container.appendingPathComponent(lockName).path, O_CREAT | O_RDWR, 0o600)
    guard lock >= 0 else { return lock }
    let deadline = Date(timeIntervalSinceNow: 2)
    while flock(lock, LOCK_EX | LOCK_NB) != 0 && Date() < deadline { usleep(20_000) }
    return lock
  }

  // MARK: - Trampoline

  private func openApp() {
    guard var components = URLComponents(string: "\(appScheme)://share") else { return }
    components.scheme = appScheme
    guard let url = components.url else { return }

    var responder: UIResponder? = self
    while let r = responder {
      if let application = r as? UIApplication {
        application.open(url, options: [:], completionHandler: nil)
        return
      }
      responder = r.next
    }
  }

  private func finish() {
    extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
  }
}
