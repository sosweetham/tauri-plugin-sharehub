[![Crates.io Version](https://img.shields.io/crates/v/tauri-plugin-sharehub)](https://crates.io/crates/tauri-plugin-sharehub)
[![NPM Version](https://img.shields.io/npm/v/@sosweetham%2Ftauri-plugin-sharehub-api)](https://www.npmjs.com/package/@sosweetham/tauri-plugin-sharehub-api)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

# tauri-plugin-sharehub

Bidirectional native sharing for [Tauri 2](https://tauri.app) apps: share text and
files **out** to other apps, and receive text, links, images, and files shared **in**
from other apps as a share target.

**Documentation:** [kodski.com/docs/sharehub](https://www.kodski.com/docs/sharehub)

| | iOS | Android |
| --- | --- | --- |
| Three pictures shared to the example app | <img src="https://raw.githubusercontent.com/sosweetham/tauri-plugin-sharehub/main/media/pick-ios.webp" width="240" alt="The iOS share sheet offers Sharehub for three pictures"> | <img src="https://raw.githubusercontent.com/sosweetham/tauri-plugin-sharehub/main/media/pick-android.webp" width="240" alt="The Android share sheet offers Sharehub for three pictures"> |
| What the app received | <img src="https://raw.githubusercontent.com/sosweetham/tauri-plugin-sharehub/main/media/received-ios.webp" width="240" alt="The received pictures and a link on iOS"> | <img src="https://raw.githubusercontent.com/sosweetham/tauri-plugin-sharehub/main/media/received-android.webp" width="240" alt="The received pictures and a link on Android"> |

## Bidirectional

Most share plugins only push content out. `sharehub` does both:

- **Share OUT.** Open the system share sheet to hand text or a file to another app.
  Backed by `UIActivityViewController` (iOS), `ACTION_SEND` (Android),
  `NSSharingServicePicker` (macOS), and `DataTransferManager` (Windows).
- **Share IN.** Register your app as a share target so other apps can send it text,
  links, images, and files. On iOS a copyable Share Extension writes the shared blobs
  plus a `manifest.json` into a shared App Group container and opens your app via a
  deep link. On Android the plugin copies the `ACTION_SEND` / `ACTION_SEND_MULTIPLE`
  streams into the app's files directory. Either way your app reads the queue with
  `getPendingShares()` and pulls bytes lazily with `readSharedItem(id)`.

## Platform support

| Capability        | iOS | Android | macOS | Windows | Linux |
| ----------------- | --- | ------- | ----- | ------- | ----- |
| Share text (OUT)  | yes | yes     | yes   | yes     | no    |
| Share file (OUT)  | yes | yes     | yes   | yes     | no    |
| Receive shares (IN) | yes | yes   | no    | no      | no    |

Desktop receive is a graceful no-op: `getPendingShares()` resolves to an empty list
rather than throwing, so the same code runs everywhere. On Linux `shareText()` and
`shareFile()` reject, because there is no common share dialog.

## Install

Add the Rust crate to your Tauri app:

```sh
cargo add tauri-plugin-sharehub
```

Add the JavaScript guest bindings with your package manager of choice:

```sh
pnpm add @sosweetham/tauri-plugin-sharehub-api
# or: npm add @sosweetham/tauri-plugin-sharehub-api
# or: yarn add @sosweetham/tauri-plugin-sharehub-api
```

Register the plugin in `src-tauri/src/lib.rs`:

```rust
// src-tauri/src/lib.rs
tauri::Builder::default()
    .plugin(tauri_plugin_sharehub::init())
    // ...
```

Grant the default permission set in your capability file, e.g.
`src-tauri/capabilities/default.json`:

```json
{
  "permissions": ["sharehub:default"]
}
```

`sharehub:default` allows every command: `share_text`, `share_file`,
`get_pending_shares`, `read_shared_item`, `clear_pending_shares`, and the listener behind
`onShare()`.

## Usage: share OUT

```ts
import { shareText, shareFile } from "@sosweetham/tauri-plugin-sharehub-api";

// Share plain text.
await shareText("Sunday hike: meet at the north gate at 9");

// Share a file by file:// URL.
await shareFile("file:///path/to/document.pdf", {
  mimeType: "application/pdf",
  title: "My Document",
});

// Anchor the share sheet (iPad / macOS, in webview coordinates).
await shareText("Hello!", {
  position: { x: 100, y: 200, preferredEdge: "bottom" },
});
```

Both calls reject with `Share cancelled` when the sheet is closed without sharing.

## Usage: share IN

> `onShare()` and `clearPendingShares(ids)` need a version newer than 0.1.3. In 0.1.3 `onShare()`
> never fires, and `clearPendingShares()` takes no ids and clears everything.

Your app receives shares by reading a queue. The reliable mechanism is to call
`getPendingShares()` on launch and again from `onShare()`, then read bytes for the items
you care about and clear them once handled. Do this one run after the other. Two runs at the
same time would both see the same items.

```ts
import {
  getPendingShares,
  readSharedItem,
  clearPendingShares,
  onShare,
} from "@sosweetham/tauri-plugin-sharehub-api";

async function handleShares() {
  const { items } = await getPendingShares();
  if (items.length === 0) return;

  for (const item of items) {
    if (item.kind === "text" || item.kind === "url") {
      console.log("shared text/link:", item.text ?? item.url);
    } else {
      // image / file: pull the bytes lazily and wrap them in a File.
      const buf = await readSharedItem(item.id);
      const file = new File([buf], item.name ?? "shared", {
        type: item.mimeType ?? "",
      });
      // ...upload or process `file`
    }
  }

  // Only clear once everything has been handled successfully. A mid-flow
  // crash leaves the share for the next launch. With the ids, a share that
  // arrived in the meantime stays in the queue.
  await clearPendingShares(items.map((item) => item.id));
}

// Each run waits for the one before it.
let lastRun = Promise.resolve();
function consumeShares() {
  lastRun = lastRun.then(handleShares).catch(console.error);
  return lastRun;
}

// Fires when a share arrives while the app is already running. It does nothing on
// desktop, where nothing can be received. Subscribe first, so that nothing falls in between.
const unsubscribe = await onShare(consumeShares);

// On launch: what arrived while the app was closed.
await consumeShares();
```

### Deep-link + App Group model

iOS only lets a separate **Share Extension** target receive system shares, so it cannot
ship inside the plugin: it must be a target in *your* app. The extension copies the
shared blobs plus a `manifest.json` into a shared **App Group** container and opens your
app at `<yourScheme>://share`. Your app handles that deep link, navigates to a share
screen, and calls `getPendingShares()`.

A copyable extension template (`ShareViewController.swift`, `Info.plist`,
`ShareExt.entitlements`) and full setup steps live in
[`extensions/ios/README.md`](extensions/ios/README.md). The key gotchas: the same App
Group must be on both the host app and the extension entitlements and registered on your
Apple Developer account, and the extension's `appScheme` must match your
`tauri-plugin-deep-link` scheme.

> **Updating from 0.1.3 or older?** The extension is a copy in your app, so updating the plugin
> does not change it, and some of the iOS fixes in 0.1.4 are in its files:
>
> - Copy [`ShareViewController.swift`](extensions/ios/ShareViewController.swift) again, and put
>   back your `appScheme` and anything else you changed.
> - In your `Info.plist`, add `CFBundleExecutable`, `CFBundleName` and
>   `NSExtensionActivationSupportsMovieWithMaxCount` as they are in
>   [this one](extensions/ios/Info.plist). Your own settings stay as they are.
> - From 0.1.2 or older, also add `SharehubAppGroup` there, with the id of your App Group. The
>   extension cannot save a share without it.

On **Android**, add an `ACTION_SEND` / `ACTION_SEND_MULTIPLE` intent filter to your main
activity in `src-tauri/gen/android/app/src/main/AndroidManifest.xml` so the system lists
your app as a share target, for example:

```xml
<intent-filter>
  <action android:name="android.intent.action.SEND" />
  <category android:name="android.intent.category.DEFAULT" />
  <data android:mimeType="*/*" />
</intent-filter>
<intent-filter>
  <action android:name="android.intent.action.SEND_MULTIPLE" />
  <category android:name="android.intent.category.DEFAULT" />
  <data android:mimeType="*/*" />
</intent-filter>
```

The plugin copies the incoming streams into the app's files directory and exposes them
through the same `getPendingShares()` / `readSharedItem()` API. Android needs no deep link:
the share itself opens your app.

## Type generation

Every shape that crosses the JS bridge is defined once in Rust, in `src/models.rs`, and
generated outward:

```
src/models.rs  ->  schemars JSON Schema  ->  Zod (guest-js/schemas.ts)
```

Run `pnpm generate-types` after editing `src/models.rs` to regenerate
`guest-js/schemas.ts` (driven by the dev-only `gen` Cargo feature). Never edit
`guest-js/schemas.ts` by hand. Inbound payloads cross from arbitrary external apps
through messy native parsing, so `getPendingShares()` validates its result at runtime
against the generated Zod schema before returning it. Outbound option types are
hand-written in `guest-js/index.ts` because they are JS-constructed arguments and need
no runtime parse.

## Credits

The share-OUT path is derived from Choochmeque's
[`tauri-plugin-sharekit`](https://github.com/Choochmeque/tauri-plugin-sharekit) (MIT).

## License

MIT
