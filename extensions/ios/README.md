# iOS Share Extension template

`tauri-plugin-sharehub` reads inbound shares from a shared **App Group** container.
iOS only lets a **Share Extension** (a separate app-extension target) receive system
shares, so it can't live inside the plugin — it must be a target in *your* app. This
folder is a copyable template for that target.

## Files

- `ShareViewController.swift` — accepts text / links / images / files, copies each
  blob into `group container/sharehub/`, appends `manifest.json`, then opens
  `<yourScheme>://share`.
- `Info.plist` — `com.apple.share-services` registration + activation rules.
- `ShareExt.entitlements` — the App Group (must match the host app).

## Setup (XcodeGen / Tauri `gen/apple`)

1. **Add an app-extension target.** In `gen/apple/project.yml` add a second target
   (`type: app-extension`), pointing its sources at where you copied
   `ShareViewController.swift`, with this `Info.plist` and `ShareExt.entitlements`,
   and add it to the main app target's `dependencies` as an embedded extension. Let
   XcodeGen regenerate `project.pbxproj` — don't hand-edit the pbxproj.

2. **App Group on BOTH targets.** Put the *same*
   `com.apple.security.application-groups` entry (`group.<your.bundle.id>`) in the host
   app's entitlements **and** `ShareExt.entitlements`, and register that App Group on
   your Apple Developer account so the provisioning profiles include it. A mismatch (or
   an unregistered group) yields an empty container at runtime — the #1 gotcha. iOS has
   no runtime API to read an extension's own entitlement, so also set the
   `SharehubAppGroup` key in this extension's `Info.plist` to that same group id. (The
   host app reads it from its own Info.plist too, but falls back to the
   `group.<bundle id>` convention, so it only needs the key for a non-conventional group.)

3. **Set your URL scheme.** In `ShareViewController.swift` set `appScheme` to your
   app's custom scheme (the one your `tauri-plugin-deep-link` config registers). The
   extension opens `<appScheme>://share`; handle that deep link in your app to navigate
   to your share screen and call `getPendingShares()`.

4. **Bundle id.** Give the extension a bundle id nested under the app, e.g.
   `your.bundle.id.share`.

> Re-running `tauri ios init` regenerates `project.yml` and drops the extra target —
> keep the `project.yml` diff handy and re-apply it (there is no script that re-injects
> it).

## Flow

```
Other app → Share → your extension
  → copy blobs + write manifest.json into the App Group `sharehub/`
  → open <scheme>://share
your app (deep link) → navigate to share screen → getPendingShares()
  → readSharedItem(id) for bytes → send → clearPendingShares()
```
