# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `clearPendingShares(ids)` removes only the items you handled, so a share that arrives in
  the meantime stays in the queue. Without ids it clears everything, as before.
- `onShare` works: its permission was missing, so it never fired. On iOS it fires when the
  app comes to the front with something new in the queue. The callback gets the same payload
  as `getPendingShares()`. When it returns a promise, the next call waits for it, and quick
  shares that were read together are handed over once.

### Fixed

- iOS links with Xcode 27 (`Undefined symbols: _init_plugin_sharehub`).
- iOS: the Share Extension's `Info.plist` has `CFBundleExecutable` and `CFBundleName`.
  Without them the app did not install.
- iOS: the Share Extension accepts videos, copies files without loading them into memory,
  and keeps the order. Copy the new `ShareViewController.swift` and `Info.plist` to get this.
- iOS: a share that arrives while the app clears items is not lost. The app and the extension
  now take turns, so this also needs the new `ShareViewController.swift`.
- iOS: the Share Extension skips folders, whose bytes nobody could read.
- iOS: `shareFile` copies the file off the main thread.
- iOS: `shareFile` sends the current file, not an older one of the same name.
- iOS: a second share while a sheet is open rejects. It used to stay pending for good.
- Android: `shareFile` no longer empties a file that is in the cache folder.
- Android: sharing resolves when an app was picked. It always rejected with `Share cancelled`.
- Android: a shared item that cannot be read no longer crashes the app, and neither does a
  full disk or a web view that is already gone.
- Android: items that point at the app's own files are refused.
- Android: a share is not received again when the app is reopened from the recent apps, and
  not lost when the system had ended the app.
- Android: the text of a multiple share is kept, and so is text with styling.
- Android: large files are copied off the UI thread.
- Android 5.0: sharing resolves when the sheet closes, because that version cannot tell what
  was picked.
- macOS and Windows: `shareFile` takes `file://` URLs, as documented.
- Windows: `shareFile` rejects a folder before the share dialog opens.

## [0.1.3]

### Fixed

- iOS now builds. The inbound App Group was discovered through `SecTaskCreateFromSelf` /
  `SecTaskCopyValueForEntitlement`, which are macOS-only and fail to compile for iOS
  ("cannot find ... in scope"). The App Group is now resolved from config instead: a
  `SharehubAppGroup` key in the host app's Info.plist, or the `group.<bundle id>`
  convention. The iOS Share Extension template reads the same `SharehubAppGroup` key.

## [0.1.2]

### Fixed

- Cap the transitive `time` dependency below 0.3.52. `time` 0.3.52 shipped a breaking
  change to `Parsable::parse` in a patch release that fails to compile `cookie` 0.18.1
  (pulled in via `tauri`'s desktop runtime), breaking any fresh dependency resolution
  (CI, the publish verify, and consumers). Stated in `Cargo.toml` so the cap applies
  everywhere, not just in a local lockfile.

## [0.1.0]

Initial release.

### Added

- Bidirectional native sharing for Tauri 2 apps.
- Share OUT: `shareText` and `shareFile` open the system share sheet.
- Share IN: the plugin acts as a share target for text, links, images, and files,
  exposed through `getPendingShares`, `readSharedItem` (lazy bytes),
  `clearPendingShares`, and a best-effort `onShare` listener.
- Platform support: iOS and Android (out and in), macOS and Windows (out only);
  desktop receive is a graceful empty no-op and Linux share-out is a no-op.
- Typed and runtime-validated JavaScript API: wire types defined once in `src/models.rs`
  and generated to Zod (`guest-js/schemas.ts`) via schemars JSON Schema, with inbound
  payloads validated against the generated schema.
- Copyable iOS Share Extension template under `extensions/ios/` for receiving system
  shares through a shared App Group plus a deep link.
