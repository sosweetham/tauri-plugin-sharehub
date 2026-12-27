# iOS Share Extension template

`tauri-plugin-sharehub` reads inbound shares from a shared **App Group** container.
iOS only lets a **Share Extension** (a separate app-extension target) receive system
shares, so it can't live inside the plugin — it must be a target in *your* app. This
folder is a copyable template for that target.

The [guide on the docs site](https://www.kodski.com/docs/sharehub/receive-ios) goes through
the whole setup step by step.

## Files

- `ShareViewController.swift` — accepts text / links / images / videos / files, copies each
  blob into `group container/sharehub/`, appends `manifest.json`, then opens
  `<yourScheme>://share`. Folders are skipped. While it writes, it locks
  `group container/sharehub.lock`, and so does the plugin while it clears items.
- `Info.plist` — `com.apple.share-services` registration + activation rules.
- `ShareExt.entitlements` — the App Group (must match the host app).

## Setup (XcodeGen / Tauri `gen/apple`)

1. **Add an app-extension target.** Copy the three files into `gen/apple/ShareExt/`. In
   `gen/apple/project.yml` add this under `targets`, next to `<app>_iOS`:

   ```yaml
     ShareExt:
       type: app-extension
       platform: iOS
       sources:
         - path: ShareExt
       settings:
         base:
           PRODUCT_BUNDLE_IDENTIFIER: your.bundle.id.share
           INFOPLIST_FILE: ShareExt/Info.plist
           CODE_SIGN_ENTITLEMENTS: ShareExt/ShareExt.entitlements
           MARKETING_VERSION: 0.1.0
           CURRENT_PROJECT_VERSION: 0.1.0
   ```

   In the `<app>_iOS` target, add the extension to `dependencies` and the App Group to
   `entitlements`:

   ```yaml
       entitlements:
         path: <app>_iOS/<app>_iOS.entitlements
         properties:
           com.apple.security.application-groups:
             - group.your.bundle.id
       dependencies:
         - target: ShareExt
   ```

   Then run `xcodegen generate` in `gen/apple`. Don't hand-edit the pbxproj or the app's
   `.entitlements`: XcodeGen writes both.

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
   extension opens `<appScheme>://share`, which starts your app or brings it to the front.
   Call `getPendingShares()` on launch, and use `onShare()` for what arrives while the app is
   running. `onShare()` misses a share that started the app.

4. **Bundle id.** Give the extension a bundle id nested under the app, e.g.
   `your.bundle.id.share`.

> The file is a copy, so it does not change when you update the plugin. After an update,
> compare it with the version here and take over what is new. For 0.1.4, copy
> `ShareViewController.swift` again and put back what you changed, such as `appScheme`. In your
> `Info.plist`, add `CFBundleExecutable`, `CFBundleName` and
> `NSExtensionActivationSupportsMovieWithMaxCount`, and keep your own settings. From 0.1.2 or
> older, also add `SharehubAppGroup` (step 2).

> Re-running `tauri ios init` regenerates `project.yml` and drops the extra target —
> keep the `project.yml` diff handy and re-apply it (there is no script that re-injects
> it).

## Flow

```
Other app → Share → your extension
  → copy blobs + write manifest.json into the App Group `sharehub/`
  → open <scheme>://share
your app (deep link) → navigate to share screen → getPendingShares()
  → readSharedItem(id) for bytes → send → clearPendingShares(ids)
```
