import LocalAuthentication
import SwiftRs
import Tauri
import UIKit
import WebKit
import SwiftUI
import UIKit
import Foundation
import Security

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

class SharehubPlugin: Plugin {
  var webview: WKWebView!
  public override func load(webview: WKWebView) {
    self.webview = webview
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

      self.manager.viewController?.present(activityViewController, animated: true, completion: nil)
    }
  }

  @objc func shareFile(_ invoke: Invoke) throws {
    let args = try invoke.parseArgs(ShareFileOptions.self)
    
    DispatchQueue.main.async {
      // Convert URL string to URL object
      guard let fileUrl = URL(string: args.url) else {
        invoke.reject("Invalid file URL")
        return
      }

      let fileManager = FileManager.default
      let tempDirectory = fileManager.temporaryDirectory
      let tempPath = tempDirectory.path + "/" + fileUrl.lastPathComponent
      let tempURL = URL(fileURLWithPath: tempPath)
      try? fileManager.copyItem(atPath:fileUrl.path , toPath: tempPath)

      var activityItems: [Any] = [tempURL]
      
      let activityViewController = UIActivityViewController(
        activityItems: activityItems,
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

      self.manager.viewController?.present(activityViewController, animated: true, completion: nil)
    }
  }

  // MARK: - Share IN (receive)

  /// Returns the items the Share Extension wrote into the App Group container.
  /// Metadata only — `path` is an absolute file URL the Rust bridge reads bytes from.
  @objc func getPendingShares(_ invoke: Invoke) {
    invoke.resolve(["items": ShareInbox.readManifest()])
  }

  /// Removes the App Group queue (manifest + copied blobs).
  @objc func clearPendingShares(_ invoke: Invoke) {
    ShareInbox.clear()
    invoke.resolve()
  }
}

/// Reads/clears the inbound share queue the Share Extension drops into the shared
/// App Group container. The plugin discovers the App Group from the host app's own
/// `com.apple.security.application-groups` entitlement, so it stays app-agnostic.
enum ShareInbox {
  static let dirName = "sharehub"
  static let manifestName = "manifest.json"

  static func appGroupIdentifier() -> String? {
    guard let task = SecTaskCreateFromSelf(nil) else { return nil }
    let key = "com.apple.security.application-groups" as CFString
    let value = SecTaskCopyValueForEntitlement(task, key, nil)
    if let groups = value as? [String] { return groups.first }
    return nil
  }

  static func sharesDir() -> URL? {
    guard let group = appGroupIdentifier(),
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return container.appendingPathComponent(dirName, isDirectory: true)
  }

  /// Reads `manifest.json` and rewrites each item's stored relative `file` name into
  /// an absolute `path` (and drops `file`) so the wire shape matches the Rust model.
  static func readManifest() -> [[String: Any]] {
    guard let dir = sharesDir() else { return [] }
    let manifestURL = dir.appendingPathComponent(manifestName)
    guard let data = try? Data(contentsOf: manifestURL),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rawItems = root["items"] as? [[String: Any]]
    else { return [] }

    return rawItems.map { raw in
      var item = raw
      if let file = raw["file"] as? String {
        item["path"] = dir.appendingPathComponent(file).path
        item.removeValue(forKey: "file")
      }
      return item
    }
  }

  static func clear() {
    guard let dir = sharesDir() else { return }
    try? FileManager.default.removeItem(at: dir)
  }
}

@_cdecl("init_plugin_sharehub")
func initPlugin() -> Plugin {
  return SharehubPlugin()
}
