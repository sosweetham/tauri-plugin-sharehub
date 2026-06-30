# tauri-plugin-sharehub — example app

A minimal, hand-authored Tauri v2 app that exercises the whole plugin surface:

- **Share out** — `shareText`, `shareFile` open the native share sheet.
- **Receive in** — the app is a share **target**: `getPendingShares`,
  `readSharedItem`, `clearPendingShares`, plus the `onShare` foreground listener.

It depends on the plugin by path (Rust) and `file:../..` (JS), so it always tracks
the local source — no published release required.

## Run

From the repository root (builds the JS bindings, then the example):

```sh
pnpm install
pnpm --filter tauri-plugin-sharehub-example tauri dev
```

Or from inside this folder:

```sh
cd examples/tauri-app
pnpm install
pnpm tauri dev          # desktop
pnpm tauri ios dev      # iOS (simulator or device)
pnpm tauri android dev  # Android
```

> The Rust `Cargo.toml` points at `../../..` and the JS `package.json` at
> `file:../..`, so install/build from this example resolve the local plugin.

## What you can try

- **Share text / Share file** open the OS share sheet. On desktop Linux these are
  no-ops; the file path is a placeholder, so on desktop you'll see a graceful error
  in the on-screen log (that's expected — point `shareFile` at a real file on device).
- **Refresh pending** calls `getPendingShares()` and lists each item (`kind` +
  name/text). Desktop reports an empty queue.
- **Read first item** calls `readSharedItem(id)` for the first image/file item and
  prints its byte length.
- **Clear** empties the queue (`clearPendingShares()`).

## Receiving shares (the inbound half)

The reliable inbound flow is: another app shares → the OS opens this app at
`sharehub-example://share` → the deep-link handler in
[`src-tauri/src/lib.rs`](src-tauri/src/lib.rs) drains the queue (and prints it to the
console) → the UI calls `getPendingShares()` / `readSharedItem()` /
`clearPendingShares()`.

The custom scheme is `sharehub-example`. It is registered for **desktop** in
`tauri.conf.json` under `plugins.deep-link.desktop.schemes`. Mobile platforms need
the platform-native registration below.

### iOS

iOS only delivers system shares to a **Share Extension** target, which must live in
*your* app (it can't ship inside the plugin). Copy the template from
[`extensions/ios/`](../../extensions/ios/) into the generated Xcode project and follow
its README:

1. Add an `app-extension` target in `gen/apple/project.yml` using
   `ShareViewController.swift`, `Info.plist`, and `ShareExt.entitlements`.
2. Put the **same** App Group on both the host app and the extension.
3. Set `appScheme` in `ShareViewController.swift` to `sharehub-example`.

Also register the custom scheme on the host app so the deep link resolves — add to
the generated `gen/apple/<app>_iOS/Info.plist`:

```xml
<key>CFBundleURLTypes</key>
<array>
  <dict>
    <key>CFBundleURLSchemes</key>
    <array>
      <string>sharehub-example</string>
    </array>
  </dict>
</array>
```

### Android

The plugin copies `ACTION_SEND` / `ACTION_SEND_MULTIPLE` streams into `filesDir`.
Make the app a share target **and** handle the `sharehub-example://share` deep link by
adding intent-filters to the main activity in the generated
`gen/android/app/src/main/AndroidManifest.xml`:

```xml
<!-- Receive shares from other apps (share target). -->
<intent-filter>
  <action android:name="android.intent.action.SEND" />
  <category android:name="android.intent.category.DEFAULT" />
  <data android:mimeType="text/*" />
  <data android:mimeType="image/*" />
  <data android:mimeType="application/*" />
</intent-filter>
<intent-filter>
  <action android:name="android.intent.action.SEND_MULTIPLE" />
  <category android:name="android.intent.category.DEFAULT" />
  <data android:mimeType="image/*" />
  <data android:mimeType="application/*" />
</intent-filter>

<!-- Custom-scheme deep link the plugin opens after copying the streams. -->
<intent-filter android:autoVerify="false">
  <action android:name="android.intent.action.VIEW" />
  <category android:name="android.intent.category.DEFAULT" />
  <category android:name="android.intent.category.BROWSABLE" />
  <data android:scheme="sharehub-example" android:host="share" />
</intent-filter>
```

## Files

```
examples/tauri-app/
├── index.html              # buttons + list + log
├── package.json            # @sosweetham/tauri-plugin-sharehub-api: file:../..
├── tsconfig.json
├── tsconfig.node.json
├── vite.config.ts
├── src/
│   ├── main.ts             # wires every plugin command to a button
│   └── styles.css
└── src-tauri/
    ├── Cargo.toml          # tauri-plugin-sharehub = { path = "../../.." }
    ├── build.rs
    ├── tauri.conf.json     # deep-link scheme: sharehub-example
    ├── capabilities/default.json
    ├── icons/              # reference only (see icons/README.md)
    └── src/
        ├── lib.rs          # registers both plugins + prints pending shares on deep link
        └── main.rs
```
