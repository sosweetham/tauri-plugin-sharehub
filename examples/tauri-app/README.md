# tauri-plugin-sharehub: example app

A small Tauri v2 app that uses the whole plugin:

- **Send** opens the share sheet with a text, a picture or a file.
- **Received** lists what other apps shared to this one, with a preview of pictures.
- **Log** shows every call and its result.

It depends on the plugin by path (Rust) and `link:../..` (JS), so it always tracks the local
source.

## Run

Build the JS bindings in the repository root first, then make the icons and start the
example:

```sh
pnpm install && pnpm build
cd examples/tauri-app
pnpm install
pnpm tauri icon app-icon.svg
pnpm tauri dev          # desktop
```

For a phone or a simulator, run `init` once, set up receiving as described below, and then
start the app. On iOS:

```sh
pnpm tauri ios init
pnpm tauri ios dev
```

On Android:

```sh
pnpm tauri android init
pnpm tauri android dev
```

On Linux the share-out calls reject. On every desktop the received list stays empty.

## Receiving on iOS

iOS only delivers shares to a **Share Extension** target, which must live in *your* app.
Follow [`extensions/ios/`](../../extensions/ios/) or the
[guide on the docs site](https://www.kodski.com/docs/sharehub/receive-ios) with these names:

| | |
| --- | --- |
| App Group | `group.com.sosweetham.sharehub.example` |
| Extension's bundle id | `com.sosweetham.sharehub.example.share` |
| `appScheme` | `sharehub-example` |

The scheme is already in `tauri.conf.json` under `plugins.deep-link`, and the build writes it
into the app's `Info.plist`.

## Receiving on Android

Add these to the main activity in the generated
`src-tauri/gen/android/app/src/main/AndroidManifest.xml`:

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

The share itself opens the app, so no deep link is involved.

## Files

```
examples/tauri-app/
├── index.html              # the page
├── app-icon.svg            # source of the icons, see Run
├── src/
│   ├── main.ts             # wires every plugin command to the page
│   └── styles.css
└── src-tauri/
    ├── tauri.conf.json     # deep-link scheme: sharehub-example
    ├── capabilities/default.json
    └── src/lib.rs          # registers both plugins, saves the sample files
```
