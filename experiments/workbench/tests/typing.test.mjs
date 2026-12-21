import assert from "node:assert/strict";
import test from "node:test";
import { build } from "esbuild";

const bundle = await build({
  stdin: {
    contents: 'export {typingSounds} from "./src/typing.ts"; export {Host} from "./src/protocol.ts";',
    resolveDir: process.cwd(),
  },
  platform: "node",
  format: "esm",
  bundle: true,
  write: false,
});
const { typingSounds, Host } = await import(
  "data:text/javascript;base64," + Buffer.from(bundle.outputFiles[0].contents).toString("base64")
);

// Only a Monaco text view is provided. This test has no window, terminal,
// clipboard, keyboard hook or native host.
function view() {
  const listeners = new Set();
  return {
    focused: true,
    hasTextFocus() {
      return this.focused;
    },
    get subscriptions() {
      return listeners.size;
    },
    onKeyDown(callback) {
      listeners.add(callback);
      return { dispose: () => listeners.delete(callback) };
    },
    type(key, options = {}, altGraphKey = false) {
      const browserEvent = Object.freeze({ isTrusted: true, key, ...options });
      for (const handle of listeners) handle({ browserEvent, altGraphKey });
    },
  };
}

test("only the selected Monaco view is subscribed, and disabling removes its listener", () => {
  const left = view(),
    right = view();
  const emitted = [];
  const follow = typingSounds((...args) => emitted.push(args));
  left.type("a");
  assert.equal(left.subscriptions, 0);
  follow(left);
  follow(left);
  assert.equal(left.subscriptions, 1);
  left.type("a");
  follow(right);
  assert.equal(left.subscriptions, 0);
  left.type("b");
  right.type("c");
  follow();
  assert.equal(right.subscriptions, 0);
  right.type("d");
  assert.deepEqual(emitted, [[], []]);
});

test("untrusted events, non-text focus, navigation, modifiers, shortcuts and paste are silent", () => {
  const source = view();
  let pulses = 0;
  typingSounds(() => pulses++)(source);
  source.type("x", { isTrusted: false });
  source.type("x", { defaultPrevented: true });
  source.focused = false;
  source.type("x");
  source.focused = true;
  for (const key of ["Control", "Meta", "Shift", "Escape", "F5", "ArrowDown", "Home", "PageUp"])
    source.type(key);
  source.type("v", { ctrlKey: true });
  source.type("v", { metaKey: true });
  source.type("Insert", { shiftKey: true });
  source.type("k", { ctrlKey: true, altKey: true });
  source.type("x", { altKey: true });
  assert.equal(pulses, 0);
  for (const key of ["a", " ", "Enter", "Backspace", "Delete", "Tab", "Dead", "Process"])
    source.type(key);
  source.type("@", { ctrlKey: true, altKey: true }, true);
  assert.equal(pulses, 9);
});

test("the switch signal is constant, transient and independent of requests and responses", async () => {
  const sent = [];
  const host = new Host(
    (raw) => sent.push(raw),
    () => assert.fail("Unexpected push"),
  );
  const source = view();
  typingSounds(() => host.typingPulse())(source);
  source.type("é", { shiftKey: true });
  source.type("b");
  assert.deepEqual(sent, ["typing-pulse", "typing-pulse"]);
  const result = host.request("ready", {});
  assert.deepEqual(JSON.parse(sent[2]), { id: 1, cmd: "ready" });
  host.receive({ id: 1, ok: true, data: {} });
  await result;

  const disconnected = new Host(
    () => {
      throw Error("Closed");
    },
    () => {},
  );
  assert.doesNotThrow(() => disconnected.typingPulse());
});
