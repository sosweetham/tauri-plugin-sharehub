import { addPluginListener, invoke } from "@tauri-apps/api/core";
import { sharePayloadSchema, type SharePayload } from "./schemas";

// Inbound share types come from `schemas.ts`, generated off src/models.rs
// (schemars JSON Schema -> Zod). Outbound option types below are hand-written
// (they're JS-constructed args, so they're typed only — no runtime parse).
export type { SharePayload };
export type SharedItem = SharePayload["items"][number];
export type SharedItemKind = SharedItem["kind"];

export interface SharePosition {
  x: number;
  y: number;
  /** macOS only: which edge the picker appears from */
  preferredEdge?: "top" | "bottom" | "left" | "right";
}

export interface ShareTextOptions {
  /** Android only */
  mimeType?: string;
  /** Position for the share sheet (iPad/macOS only) */
  position?: SharePosition;
}

export interface ShareFileOptions {
  mimeType?: string;
  title?: string;
  /** Position for the share sheet (iPad/macOS only) */
  position?: SharePosition;
}

// ----- Share OUT -----

/**
 * Opens the native sharing interface to share the specified text.
 *
 * ```javascript
 * import { shareText } from "@sosweetham/tauri-plugin-sharehub-api";
 * await shareText('I am a shared message');
 * ```
 */
export async function shareText(
  text: string,
  options?: ShareTextOptions,
): Promise<void> {
  await invoke("plugin:sharehub|share_text", {
    text,
    ...options,
  });
}

/**
 * Opens the native sharing interface to share a file.
 *
 * ```javascript
 * import { shareFile } from "@sosweetham/tauri-plugin-sharehub-api";
 * await shareFile('file:///path/to/file.pdf', {
 *   mimeType: 'application/pdf',
 *   title: 'Document.pdf'
 * });
 * ```
 * @param url - The file URL to share (must be a file:// URL)
 * @param options - Optional settings including MIME type and title
 */
export async function shareFile(
  url: string,
  options?: ShareFileOptions,
): Promise<void> {
  await invoke("plugin:sharehub|share_file", {
    url,
    ...options,
  });
}

// ----- Share IN (receive / share-target) -----

/**
 * Returns the items currently waiting to be consumed by this app (metadata only).
 * Does **not** clear the queue — call {@link clearPendingShares} once handled, so a
 * mid-flow crash leaves the share for next launch.
 *
 * The result is validated against {@link sharePayloadSchema} (generated from the Rust
 * models): this is the one boundary where data originates from arbitrary external apps
 * via messy native parsing, so the runtime check earns its keep. On platforms without
 * an in-app share target (desktop) this resolves to an empty list rather than throwing.
 */
export async function getPendingShares(): Promise<SharePayload> {
  const raw = await invoke("plugin:sharehub|get_pending_shares");
  return sharePayloadSchema.parse(raw);
}

/**
 * Reads the raw bytes of a pending `image`/`file` item by id, returned as an
 * `ArrayBuffer`. Wrap it in a `File`/`Blob` to upload:
 *
 * ```javascript
 * const buf = await readSharedItem(item.id);
 * const file = new File([buf], item.name ?? "shared", { type: item.mimeType });
 * ```
 */
export async function readSharedItem(id: string): Promise<ArrayBuffer> {
  return await invoke<ArrayBuffer>("plugin:sharehub|read_shared_item", { id });
}

/**
 * Removes items from the queue, with their copied files. Call it only after they have been
 * handled.
 *
 * Pass the ids of the items you handled, and a share that arrived in the meantime stays:
 *
 * ```javascript
 * await clearPendingShares(items.map((item) => item.id));
 * ```
 * @param ids - The items to remove. Everything when left out.
 */
export async function clearPendingShares(ids?: string[]): Promise<void> {
  await invoke("plugin:sharehub|clear_pending_shares", { ids });
}

/**
 * Calls back with the whole queue when something is shared to the app while it is already
 * running: at once on Android, and on iOS when the app comes to the front.
 *
 * One callback runs at a time. When yours returns a promise, the next one waits for it, so a
 * callback that ends with {@link clearPendingShares} sees every share once.
 *
 * It does not report what arrived before you subscribed, so also call
 * {@link getPendingShares} on launch. Where nothing can be received (desktop) it does
 * nothing.
 *
 * @returns an unsubscribe function.
 */
export async function onShare(
  cb: (payload: SharePayload) => void | Promise<void>,
): Promise<() => void> {
  let stopped = false;
  let running = false;
  let again = false;
  let handed = new Set<string>();

  const read = async () => {
    again = true;
    if (running) return;
    running = true;
    while (again && !stopped) {
      again = false;
      try {
        const payload = await getPendingShares();
        // Two quick shares can both be in the first read. The second then finds nothing new.
        const isNew = payload.items.some((item) => !handed.has(item.id));
        handed = new Set(payload.items.map((item) => item.id));
        if (isNew && !stopped) await cb(payload);
      } catch (error) {
        console.error("sharehub: onShare failed", error);
      }
    }
    running = false;
  };

  try {
    const listener = await addPluginListener(
      "sharehub",
      "received",
      () => void read(),
    );
    return () => {
      stopped = true;
      void listener.unregister();
    };
  } catch {
    return () => {};
  }
}
