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

beforeEach(() => {
  calls = [];
  queue = { items: [{ id: "1", kind: "text", text: "hi" }] };
  callbacks = [];
  listening = true;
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

test("onShare does nothing where shares cannot be received", async () => {
  listening = false;
  const stop = await onShare(() => assert.fail("nothing should arrive"));
  stop();
});
