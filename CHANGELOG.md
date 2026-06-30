# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
