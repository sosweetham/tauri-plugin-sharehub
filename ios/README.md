# tauri-plugin-sharehub (iOS)

The iOS half of the `sharehub` Tauri plugin. It provides the native share
surface on iOS:

- **Share out** — presents a `UIActivityViewController` for `shareText` and
  `shareFile`.
- **Share in** — receives items handed off by the bundled Share Extension
  (see `../extensions/ios/`) through the app's App Group and the
  `<scheme>://share` deep link, surfaced to JavaScript via `getPendingShares`,
  `readSharedItem`, and `clearPendingShares`.

## Layout

- `Sources/SharehubPlugin.swift` — the `SharehubPlugin` class plus the
  `init_plugin_sharehub` C entry point Tauri calls to register the plugin.
- `Package.swift` — the Swift Package manifest for this target.

## How Tauri consumes it

This directory is a local Swift package, not something you build directly. The
Rust crate points Tauri at it via `.ios_path("ios")` in `build.rs`. When you run
`tauri ios dev` / `tauri ios build`, Tauri adds `Package.swift` to the generated
Xcode project and resolves its `Tauri` dependency from `../.tauri/tauri-api`. At
runtime, `src/mobile.rs` registers the plugin through the `init_plugin_sharehub`
binding, wiring the Swift implementation into the WebView.
