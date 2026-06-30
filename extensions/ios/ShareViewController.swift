//
//  ShareViewController.swift  (tauri-plugin-sharehub — iOS Share Extension template)
//
//  Copy this into your app's Share Extension target. It accepts text / links /
//  images / files, copies each blob into the shared App Group container under
//  `sharehub/`, writes/append a `manifest.json`, then trampolines into your app via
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

class ShareViewController: UIViewController {

  // === Configure for your app ===
  /// Your app's custom URL scheme — the extension opens `<appScheme>://share`.
  private let appScheme = "YOUR_APP_SCHEME"

  private let dirName = "sharehub"
  private let manifestName = "manifest.json"

  // Common UTI identifiers (raw strings keep this iOS 13+ safe, no UTType gating).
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

  private func sharesDir() -> URL? {
    guard let group = appGroupIdentifier(),
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    let dir = container.appendingPathComponent(dirName, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  // MARK: - Pipeline

  private func process() {
    guard let dir = sharesDir() else { return finish() }

    let providers =
      (extensionContext?.inputItems as? [NSExtensionItem])?
      .flatMap { $0.attachments ?? [] } ?? []

    var collected: [[String: Any]] = []
    let lock = NSLock()
    let group = DispatchGroup()

    for provider in providers {
      group.enter()
      handle(provider, dir: dir) { item in
        if let item = item {
          lock.lock()
          collected.append(item)
          lock.unlock()
        }
        group.leave()
      }
    }

    group.notify(queue: .main) {
      self.appendManifest(collected, dir: dir)
      self.openApp()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.finish() }
    }
  }

  private func handle(
    _ provider: NSItemProvider, dir: URL, completion: @escaping ([String: Any]?) -> Void
  ) {
    if provider.hasItemConformingToTypeIdentifier(kImage) {
      provider.loadItem(forTypeIdentifier: kImage, options: nil) { item, _ in
        completion(self.copyBlob(item, dir: dir, kind: "image"))
      }
      return
    }
    if provider.hasItemConformingToTypeIdentifier(kFileURL) {
      provider.loadItem(forTypeIdentifier: kFileURL, options: nil) { item, _ in
        completion(self.copyBlob(item, dir: dir, kind: "file"))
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
    completion(nil)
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

  /// Copies an image/file provider payload (URL / Data / UIImage) into the App Group.
  private func copyBlob(_ item: Any?, dir: URL, kind: String) -> [String: Any]? {
    let id = UUID().uuidString

    func write(_ data: Data, name: String, mime: String) -> [String: Any] {
      let ext = (name as NSString).pathExtension
      let file = ext.isEmpty ? id : "\(id).\(ext)"
      let dest = dir.appendingPathComponent(file)
      try? data.write(to: dest)
      return [
        "id": id, "kind": kind, "name": name, "mimeType": mime,
        "size": (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? data.count,
        "file": file,
      ]
    }

    if let url = item as? URL ?? (item as? NSURL) as URL? {
      guard let data = try? Data(contentsOf: url) else { return nil }
      return write(data, name: url.lastPathComponent, mime: mimeForExtension(url.pathExtension))
    }
    if let image = item as? UIImage, let data = image.jpegData(compressionQuality: 0.95) {
      return write(data, name: "\(id).jpg", mime: "image/jpeg")
    }
    if let data = item as? Data {
      return write(data, name: id, mime: "application/octet-stream")
    }
    return nil
  }

  private func mimeForExtension(_ ext: String) -> String {
    switch ext.lowercased() {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "gif": return "image/gif"
    case "webp": return "image/webp"
    case "heic": return "image/heic"
    case "pdf": return "application/pdf"
    case "txt": return "text/plain"
    default: return "application/octet-stream"
    }
  }

  // MARK: - Manifest

  private func appendManifest(_ newItems: [[String: Any]], dir: URL) {
    guard !newItems.isEmpty else { return }
    let manifestURL = dir.appendingPathComponent(manifestName)
    var items: [[String: Any]] = []
    if let data = try? Data(contentsOf: manifestURL),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let existing = root["items"] as? [[String: Any]]
    {
      items = existing
    }
    items.append(contentsOf: newItems)
    if let data = try? JSONSerialization.data(withJSONObject: ["items": items]) {
      try? data.write(to: manifestURL)
    }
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
