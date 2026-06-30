import "./styles.css";
import {
  shareText,
  shareFile,
  getPendingShares,
  readSharedItem,
  clearPendingShares,
  onShare,
  type SharePayload,
  type SharedItem,
} from "@sosweetham/tauri-plugin-sharehub-api";

const logEl = document.querySelector<HTMLPreElement>("#log")!;
const itemsEl = document.querySelector<HTMLUListElement>("#items")!;

let pending: SharePayload = { items: [] };

function log(message: string): void {
  const time = new Date().toLocaleTimeString();
  logEl.textContent = `[${time}] ${message}\n${logEl.textContent ?? ""}`;
}

/** Short, human-readable label for a received item. */
function labelFor(item: SharedItem): string {
  switch (item.kind) {
    case "text":
      return item.text ?? "(empty text)";
    case "url":
      return item.url ?? item.text ?? "(empty url)";
    case "image":
    case "file":
      return item.name ?? item.mimeType ?? "(unnamed)";
    default:
      return "(unknown)";
  }
}

function renderPending(): void {
  itemsEl.replaceChildren();
  if (pending.items.length === 0) {
    const li = document.createElement("li");
    li.className = "empty";
    li.textContent = "No pending shares.";
    itemsEl.append(li);
    return;
  }
  for (const item of pending.items) {
    const li = document.createElement("li");
    const kind = document.createElement("span");
    kind.className = "kind";
    kind.textContent = item.kind;
    const label = document.createElement("span");
    label.className = "label";
    label.textContent = labelFor(item);
    li.append(kind, label);
    itemsEl.append(li);
  }
}

// ----- Share out -----

document.querySelector("#share-text")!.addEventListener("click", async () => {
  try {
    await shareText("Hello from the tauri-plugin-sharehub example!");
    log("shareText: opened the native share sheet.");
  } catch (err) {
    log(`shareText failed: ${err}`);
  }
});

document.querySelector("#share-file")!.addEventListener("click", async () => {
  // Placeholder path. On a real device, point this at a file your app owns
  // (e.g. one written into the app data dir). Desktop Linux is a no-op.
  const url = "file:///path/to/example.txt";
  try {
    await shareFile(url, { mimeType: "text/plain", title: "example.txt" });
    log(`shareFile: opened the native share sheet for ${url}.`);
  } catch (err) {
    log(`shareFile failed (expected on desktop / for a missing path): ${err}`);
  }
});

// ----- Receive in -----

document.querySelector("#refresh")!.addEventListener("click", async () => {
  try {
    pending = await getPendingShares();
    renderPending();
    log(`getPendingShares: ${pending.items.length} item(s) waiting.`);
  } catch (err) {
    log(`getPendingShares failed: ${err}`);
  }
});

document.querySelector("#read-first")!.addEventListener("click", async () => {
  const first = pending.items[0];
  if (!first) {
    log("read first: nothing pending — refresh first.");
    return;
  }
  if (first.kind === "text" || first.kind === "url") {
    log(`read first: "${first.kind}" item carries no bytes (text only).`);
    return;
  }
  try {
    const buf = await readSharedItem(first.id);
    log(`readSharedItem(${first.id}): ${buf.byteLength} bytes.`);
  } catch (err) {
    log(`readSharedItem failed: ${err}`);
  }
});

document.querySelector("#clear")!.addEventListener("click", async () => {
  try {
    await clearPendingShares();
    pending = { items: [] };
    renderPending();
    log("clearPendingShares: queue emptied.");
  } catch (err) {
    log(`clearPendingShares failed: ${err}`);
  }
});

// Best-effort foreground listener for shares that arrive while running.
void onShare((payload) => {
  pending = payload;
  renderPending();
  log(`onShare: received ${payload.items.length} item(s) live.`);
});

// On launch, surface anything that arrived via a cold-start deep link.
void getPendingShares()
  .then((payload) => {
    pending = payload;
    renderPending();
    if (payload.items.length > 0) {
      log(`startup: ${payload.items.length} pending share item(s).`);
    }
  })
  .catch(() => {
    /* empty on desktop */
  });

log("ready. Share out with the top buttons; receive in via the OS share sheet.");
