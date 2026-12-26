import LocalAuthentication
import SwiftRs
import Tauri
import UIKit
import WebKit
import SwiftUI
import UIKit
import Foundation

struct SharePosition: Decodable {
  let x: Double
  let y: Double
  let preferredEdge: String?  // ignored on iOS
}

struct ShareOptions: Decodable {
  let text: String
  let position: SharePosition?
}

struct ShareFileOptions: Decodable {
  let url: String
  let title: String?
  let position: SharePosition?
}

struct ClearOptions: Decodable {
  let ids: [String]?  // everything when left out
}

class SharehubPlugin: Plugin {
  var webview: WKWebView!
  public override func load(webview: WKWebView) {
    self.webview = webview
    NotificationCenter.default.addObserver(
      self, selector: #selector(announceShares), name: UIApplication.didBecomeActiveNotification,
      object: nil)
  }

  private var announced = Set<String>()

  /// Reads and changes the queue one after the other, away from the thread that every plugin's
  /// calls come in on, because a change may have to wait for the Share Extension.
  private let inbox = DispatchQueue(label: "sharehub.inbox")

  /// The Share Extension is another process, so nothing tells us when it adds to the queue. It
  /// opens the app right after, which makes this the moment to look for something new.
  @objc private func announceShares() {
    let ids = Set(ShareInbox.readManifest().compactMap { $0["id"] as? String })
    let isNew = !ids.isSubset(of: announced)
    announced = ids
    // onShare: the JavaScript side reads the queue when it hears this.
    if isNew { trigger("received", data: JSObject()) }
  }

  /// UIKit ignores a second sheet while one is open, and then the call would never finish.
  private func present(_ sheet: UIViewController, _ invoke: Invoke) {
    guard let parent = manager.viewController, parent.presentedViewController == nil else {
      invoke.reject("Another sheet is already open")
      return
    }
    parent.present(sheet, animated: true, completion: nil)
  }

  @objc func shareText(_ invoke: Invoke) throws {
    let args = try invoke.parseArgs(ShareOptions.self)

    DispatchQueue.main.async {
      let activityViewController = UIActivityViewController(activityItems: [args.text], applicationActivities: nil)

      // Display as popover on iPad as required by Apple
      let posX = args.position?.x ?? Double(self.webview.bounds.midX)
      let posY = args.position?.y ?? Double(self.webview.bounds.midY)
      activityViewController.popoverPresentationController?.sourceView = self.webview
      activityViewController.popoverPresentationController?.sourceRect = CGRect(
        x: posX,
        y: posY,
        width: 0.0,
        height: 0.0
      )

      activityViewController.completionWithItemsHandler = { _, completed, _, error in
        if let error = error {
          invoke.reject(error.localizedDescription)
        } else if completed {
          invoke.resolve()
        } else {
          invoke.reject("Share cancelled")
        }
      }

      self.present(activityViewController, invoke)
    }
  }

  @objc func shareFile(_ invoke: Invoke) throws {
    let args = try invoke.parseArgs(ShareFileOptions.self)

    // A large file takes a while to copy, so not on the main thread.
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let copy = try ShareOutbox.copy(args.url)
        DispatchQueue.main.async { self.presentFile(copy, args, invoke) }
      } catch {
        invoke.reject(error.localizedDescription)
      }
    }
  }

  private func presentFile(_ tempURL: URL, _ args: ShareFileOptions, _ invoke: Invoke) {
    let activityViewController = UIActivityViewController(
      activityItems: [tempURL],
      applicationActivities: nil
    )

    // Display as popover on iPad as required by Apple
    let posX = args.position?.x ?? Double(self.webview.bounds.midX)
    let posY = args.position?.y ?? Double(self.webview.bounds.midY)
    activityViewController.popoverPresentationController?.sourceView = self.webview
    activityViewController.popoverPresentationController?.sourceRect = CGRect(
      x: posX,
      y: posY,
      width: 0.0,
      height: 0.0
    )

    activityViewController.completionWithItemsHandler = { _, completed, _, error in
      if let error = error {
        invoke.reject(error.localizedDescription)
      } else if completed {
        invoke.resolve()
      } else {
        invoke.reject("Share cancelled")
      }
    }

    self.present(activityViewController, invoke)
  }

  // MARK: - Share IN (receive)

  /// Returns the items the Share Extension wrote into the App Group container.
  /// Metadata only — `path` is an absolute file URL the Rust bridge reads bytes from.
  @objc func getPendingShares(_ invoke: Invoke) {
    inbox.async { invoke.resolve(["items": ShareInbox.readManifest()]) }
  }

  /// Removes some items from the App Group queue, or all of them, and their copied blobs.
  @objc func clearPendingShares(_ invoke: Invoke) throws {
    let ids = try invoke.parseArgs(ClearOptions.self).ids
    inbox.async {
      do {
        if let ids = ids {
          try ShareInbox.remove(Set(ids))
        } else {
          try ShareInbox.clear()
        }
        invoke.resolve()
      } catch {
        invoke.reject(error.localizedDescription)
      }
    }
  }
}

/// Copies of the files being shared out, in the temporary folder.
enum ShareOutbox {
  /// Copies a file, given as a `file://` URL or a plain path, and returns the copy. Each one
  /// gets its own folder: with a shared one, a file that was shared before under the same name
  /// was still there, and the old contents went out again.
  static func copy(_ source: String) throws -> URL {
    let files = FileManager.default
    let sourceURL =
      source.lowercased().hasPrefix("file://") ? URL(string: source) : URL(fileURLWithPath: source)
    guard let sourceURL = sourceURL, sourceURL.isFileURL else {
      throw CocoaError(.fileReadInvalidFileName)
    }

    let outbox = files.temporaryDirectory.appendingPathComponent("sharehub-out", isDirectory: true)
    let yesterday = Date(timeIntervalSinceNow: -24 * 60 * 60)
    for old in (try? files.contentsOfDirectory(
      at: outbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    {
      let date = try? old.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      if let date = date, date < yesterday { try? files.removeItem(at: old) }
    }

    let folder = outbox.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appendingPathComponent(sourceURL.lastPathComponent)
    try files.copyItem(at: sourceURL, to: copy)
    return copy
  }
}

/// Reads/clears the inbound share queue the Share Extension drops into the shared
/// App Group container. iOS has no public API to read the app's own entitlements at
/// runtime (the `SecTask*` calls are macOS-only), so the App Group is resolved from
/// config rather than the entitlement.
enum ShareInbox {
  static let dirName = "sharehub"
  static let manifestName = "manifest.json"
  /// Next to the folder and not in it, because `clear` deletes the folder.
  static let lockName = "sharehub.lock"

  struct Busy: LocalizedError {
    let errorDescription: String? = "The share queue is in use, try again"
  }

  /// Resolve the App Group container id:
  ///   1. an explicit `SharehubAppGroup` string in the host app's Info.plist, else
  ///   2. the `group.<bundle id>` convention (the common single-app Tauri setup).
  static func appGroupIdentifier() -> String? {
    if let configured = Bundle.main.object(forInfoDictionaryKey: "SharehubAppGroup")
      as? String, !configured.isEmpty
    {
      return configured
    }
    if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
      return "group.\(bundleId)"
    }
    return nil
  }

  static func sharesDir() -> URL? {
    guard let group = appGroupIdentifier(),
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return container.appendingPathComponent(dirName, isDirectory: true)
  }

  /// Changes the queue while the Share Extension, which is another process, keeps off it.
  /// `ShareViewController.swift` takes the same lock. Both hold it for a moment only, so after
  /// two seconds something is wrong, and giving up beats waiting for good.
  ///
  /// Reading needs no lock: the manifest is replaced in one step.
  private static func locked(_ dir: URL, _ change: () throws -> Void) throws {
    let path = dir.deletingLastPathComponent().appendingPathComponent(lockName).path
    let lock = open(path, O_CREAT | O_RDWR, 0o600)
    guard lock >= 0 else { throw Busy() }
    defer { close(lock) }  // This also unlocks it.
    let deadline = Date(timeIntervalSinceNow: 2)
    while flock(lock, LOCK_EX | LOCK_NB) != 0 {
      guard Date() < deadline else { throw Busy() }
      usleep(20_000)
    }
    try change()
  }

  /// Reads `manifest.json` and rewrites each item's stored relative `file` name into
  /// an absolute `path` (and drops `file`) so the wire shape matches the Rust model.
  static func readManifest() -> [[String: Any]] {
    guard let dir = sharesDir() else { return [] }
    return rawItems(in: dir).map { raw in
      var item = raw
      if let file = raw["file"] as? String {
        item["path"] = dir.appendingPathComponent(file).path
        item.removeValue(forKey: "file")
      }
      return item
    }
  }

  private static func rawItems(in dir: URL) -> [[String: Any]] {
    guard let data = try? Data(contentsOf: dir.appendingPathComponent(manifestName)),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let items = root["items"] as? [[String: Any]]
    else { return [] }
    return items
  }

  static func remove(_ ids: Set<String>) throws {
    guard let dir = sharesDir() else { return }
    try locked(dir) {
      let items = rawItems(in: dir)
      let gone = items.filter { ids.contains($0["id"] as? String ?? "") }
      guard !gone.isEmpty else { return }
      let kept = items.filter { !ids.contains($0["id"] as? String ?? "") }
      let data = try JSONSerialization.data(withJSONObject: ["items": kept])
      try data.write(to: dir.appendingPathComponent(manifestName), options: .atomic)
      for file in gone.compactMap({ $0["file"] as? String }) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
      }
    }
  }

  static func clear() throws {
    guard let dir = sharesDir() else { return }
    try locked(dir) {
      guard FileManager.default.fileExists(atPath: dir.path) else { return }
      try FileManager.default.removeItem(at: dir)
    }
  }
}

@_cdecl("init_plugin_sharehub")
public func initPlugin() -> Plugin {
  return SharehubPlugin()
}
