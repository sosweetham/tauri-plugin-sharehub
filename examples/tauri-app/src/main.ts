import "./styles.css";
import { invoke } from "@tauri-apps/api/core";
import {
  shareText,
  shareFile,
  getPendingShares,
  readSharedItem,
  clearPendingShares,
  onShare,
  type SharedItem,
} from "@sosweetham/tauri-plugin-sharehub-api";

const $ = <T extends HTMLElement>(id: string) =>
  document.getElementById(id) as T;

function log(message: string): void {
  const time = new Date().toLocaleTimeString();
  $("log").textContent = `${time}  ${message}\n${$("log").textContent ?? ""}`;
}

// ----- Share out -----

/** Runs a share and says how it ended. A closed share sheet rejects too. */
async function share(what: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
    log(`${what}: shared`);
  } catch (err) {
    log(`${what}: ${err}`);
  }
}

/** Asks the Rust side to write the bytes to a real file, and returns its file:// URL. */
const saveSample = (name: string, bytes: Uint8Array): Promise<string> =>
  invoke("save_sample", { name, bytes: Array.from(bytes) });

/** A little landscape, so there is a picture to share without shipping one. */
async function drawPicture(): Promise<Uint8Array> {
  const canvas = document.createElement("canvas");
  canvas.width = 900;
  canvas.height = 600;
  const c = canvas.getContext("2d")!;
  const sky = c.createLinearGradient(0, 0, 0, 600);
  sky.addColorStop(0, "#f6b26b");
  sky.addColorStop(1, "#fde7c8");
  c.fillStyle = sky;
  c.fillRect(0, 0, 900, 600);
  c.fillStyle = "#fff6e5";
  c.beginPath();
  c.arc(640, 210, 70, 0, Math.PI * 2);
  c.fill();
  const hill = (color: string, base: number, height: number, shift: number) => {
    c.fillStyle = color;
    c.beginPath();
    c.moveTo(0, 600);
    for (let x = 0; x <= 900; x += 10) {
      c.lineTo(x, base - Math.sin((x + shift) / 150) * height);
    }
    c.lineTo(900, 600);
    c.fill();
  };
  hill("#c98a5b", 380, 60, 0);
  hill("#8f6a4f", 450, 45, 260);
  hill("#4f4a3f", 530, 30, 90);
  const blob = await new Promise<Blob>((done) =>
    canvas.toBlob((b) => done(b!), "image/png"),
  );
  return new Uint8Array(await blob.arrayBuffer());
}

$("share-text").addEventListener("click", () =>
  share("shareText", () => shareText($<HTMLTextAreaElement>("text").value)),
);

$("share-picture").addEventListener("click", () =>
  share("shareFile", async () => {
    const url = await saveSample("north-gate.png", await drawPicture());
    await shareFile(url, { mimeType: "image/png", title: "North gate" });
  }),
);

$("share-file").addEventListener("click", () =>
  share("shareFile", async () => {
    const notes = $<HTMLTextAreaElement>("text").value;
    const url = await saveSample(
      "hike-notes.txt",
      new TextEncoder().encode(notes),
    );
    await shareFile(url, { mimeType: "text/plain", title: "Hike notes" });
  }),
);

// ----- Receive in -----

const size = (bytes: number) =>
  bytes < 1000
    ? `${bytes} bytes`
    : bytes < 1_000_000
      ? `${Math.round(bytes / 1000)} KB`
      : `${(bytes / 1_000_000).toFixed(1)} MB`;

const pictures = new Map<string, Promise<string>>();

/** The bytes of a picture, read once and kept as a blob: URL. */
function pictureUrl(item: SharedItem): Promise<string> {
  let url = pictures.get(item.id);
  if (!url) {
    url = readSharedItem(item.id).then((bytes) =>
      URL.createObjectURL(
        new Blob([bytes], { type: item.mimeType ?? undefined }),
      ),
    );
    pictures.set(item.id, url);
    // Try again next time, instead of keeping the failure.
    url.catch(() => {
      if (pictures.get(item.id) === url) pictures.delete(item.id);
    });
  }
  return url;
}

function forgetPictures(): void {
  for (const url of pictures.values()) {
    url.then(URL.revokeObjectURL, () => {});
  }
  pictures.clear();
}

function row(item: SharedItem): HTMLLIElement {
  const li = document.createElement("li");
  const badge = document.createElement(item.kind === "image" ? "img" : "span");
  badge.className = "badge";
  if (badge instanceof HTMLImageElement) {
    badge.alt = "";
    pictureUrl(item).then(
      (url) => (badge.src = url),
      (err) => log(`readSharedItem: ${err}`),
    );
  } else {
    badge.textContent = { text: "Aa", url: "www", file: "file" }[
      item.kind as "text" | "url" | "file"
    ];
  }

  const body = document.createElement("div");
  const title = document.createElement("strong");
  title.textContent = item.url ?? item.text ?? item.name ?? "Untitled";
  const detail = document.createElement("small");
  detail.textContent = [
    item.kind,
    item.mimeType,
    item.size == null ? null : size(item.size),
  ]
    .filter(Boolean)
    .join(" · ");
  body.append(title, detail);
  li.append(badge, body);
  return li;
}

let latest = 0;

async function refresh(why: string): Promise<void> {
  const mine = ++latest;
  try {
    const { items } = await getPendingShares();
    // A newer refresh has started, and its answer is the one to show.
    if (mine !== latest) return;
    log(`${why}: ${items.length} waiting`);
    if (items.length > 0) {
      $("items").replaceChildren(...items.map(row));
    } else {
      const empty = document.createElement("li");
      empty.className = "empty";
      empty.textContent = "Share something to this app and it shows up here.";
      $("items").replaceChildren(empty);
    }
  } catch (err) {
    log(`getPendingShares: ${err}`);
  }
}

$("refresh").addEventListener("click", () => refresh("refresh"));

$("clear").addEventListener("click", async () => {
  try {
    await clearPendingShares();
    forgetPictures();
  } catch (err) {
    log(`clearPendingShares: ${err}`);
  }
  await refresh("clear");
});

// What arrived while the app was closed, then what arrives while it is running.
void refresh("start");
void onShare(() => refresh("onShare"));
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") void refresh("visible");
});
