// Runs against the built package: pnpm build && pnpm test
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import {
  clearPendingShares,
  getPendingShares,
  onShare,
} from "../dist-js/index.js";

let calls;
let queue;
let callbacks;
let listening;
let index;

beforeEach(() => {
  calls = [];
  queue = { items: [{ id: "1", kind: "text", text: "hi" }] };
  callbacks = [];
  listening = true;
  index = 0;
  globalThis.window = {
    __TAURI_INTERNALS__: {
      transformCallback: (callback) => callbacks.push(callback) - 1,
      unregisterCallback: () => {},
      invoke: async (command, args) => {
        calls.push([command.replace("plugin:sharehub|", ""), args]);
        if (command.endsWith("get_pending_shares")) return queue;
        if (command.endsWith("register_listener") && !listening) {
          throw new Error("Command not found");
        }
      },
    },
  };
});

test("getPendingShares keeps the file path out of the result", async () => {
  queue.items[0].path = "/private/secret";
  assert.deepEqual(await getPendingShares(), {
    items: [{ id: "1", kind: "text", text: "hi" }],
  });
});

test("getPendingShares rejects a shape it does not know", async () => {
  queue = { items: [{ id: "1", kind: "contact" }] };
  await assert.rejects(getPendingShares());
});

test("clearPendingShares passes the ids on", async () => {
  await clearPendingShares(["1"]);
  await clearPendingShares();
  assert.deepEqual(calls, [
    ["clear_pending_shares", { ids: ["1"] }],
    ["clear_pending_shares", { ids: undefined }],
  ]);
});

test("onShare hands over the queue when something arrives", async () => {
  const received = new Promise((resolve) => void onShare(resolve));
  while (callbacks.length === 0) await new Promise(setImmediate);
  callbacks[0]({ index: 0, message: {} });
  assert.deepEqual(await received, queue);
});

/** Subscribes, and returns what tells the listener that something arrived. */
async function listen(callback) {
  await onShare(callback);
  return () => callbacks[0]({ index: index++, message: {} });
}
const text = (id) => ({ id, kind: "text", text: id });
/**
 * Lets everything that is queued finish. Nothing here waits for a clock: promises are done before
 * the next turn of the event loop, and a callback above takes one turn. So this counts turns.
 */
const settle = async () => {
  for (let turn = 0; turn < 50; turn++) await new Promise(setImmediate);
};

test("onShare hands over two quick shares once", async () => {
  const seen = [];
  const arrive = await listen(({ items }) => {
    seen.push(items.map((item) => item.id));
  });
  queue = { items: [text("1"), text("2")] };
  arrive();
  arrive();
  await settle();
  assert.deepEqual(seen, [["1", "2"]]);
});

test("onShare waits for the callback before the next one", async () => {
  const seen = [];
  const arrive = await listen(async ({ items }) => {
    seen.push(...items.map((item) => item.id));
    await new Promise(setImmediate);
    const ids = items.map((item) => item.id);
    queue = { items: queue.items.filter((item) => !ids.includes(item.id)) };
  });
  arrive();
  await new Promise(setImmediate);
  queue = { items: [...queue.items, text("2")] };
  arrive();
  await settle();
  assert.deepEqual(seen, ["1", "2"]);
});

test("onShare goes on after a failure", async (t) => {
  const errors = t.mock.method(console, "error", () => {});
  const seen = [];
  const arrive = await listen(({ items }) => {
    seen.push(items.length);
    if (seen.length === 1) throw new Error("upload failed");
  });
  const good = queue;
  queue = { items: "broken" };
  arrive();
  await settle();
  queue = good;
  arrive();
  await settle();
  queue = { items: [...good.items, text("2")] };
  arrive();
  await settle();
  assert.deepEqual(seen, [1, 2]);
  assert.equal(errors.mock.callCount(), 2);
});

test("onShare does nothing where shares cannot be received", async () => {
  listening = false;
  const stop = await onShare(() => assert.fail("nothing should arrive"));
  stop();
});
