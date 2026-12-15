import test from "node:test";
import assert from "node:assert/strict";
import { connect, Host } from "../src/protocol.ts";
import {
  describeLanguage,
  fontSize,
  keyOf,
  lineColumn,
  quickLocation,
  matchPreview,
  locator,
  nameOf,
  relativePath,
  saveHint,
  shortcutNumber,
  rank,
  Revision,
  SessionDispatch,
  snapshot,
} from "../src/core.ts";

test("corner and tab shortcuts use the number row on shifted keyboard layouts", () => {
  assert.equal(shortcutNumber("Digit1", "!"), 1);
  assert.equal(shortcutNumber("Digit6", "^"), 6);
  assert.equal(shortcutNumber("Numpad4", "ArrowLeft"), 4);
  assert.equal(shortcutNumber("", "9"), 9);
  assert.equal(shortcutNumber("Digit0", "0"), 0);
  assert.equal(shortcutNumber("F4", "F4"), 0);
});

test("file names and IPC locators keep assets separate from project paths", () => {
  const project = { relative: "docs\\Notes.md" };
  const asset = { asset: "origin-12", name: "Notes.md" };
  assert.equal(nameOf(project), "Notes.md");
  assert.equal(keyOf(project), keyOf({ relative: "DOCS/notes.md" }));
  assert.notEqual(keyOf(project), keyOf(asset));
  assert.deepEqual(locator(asset), { asset: "origin-12" });
});

test("new files use relative Windows-compatible names", () => {
  assert.equal(relativePath("src\\新建 🌊.ts"), "src/新建 🌊.ts");
  for (const bad of [
    "",
    "C:\\Users\\test",
    "../folder",
    "./a",
    "file/../../a",
    "//host/share",
    "a//b",
    "/a",
    "a:meta",
    "x/LPT1.txt",
    "src/.Git/config",
    "海".repeat(80) + ".txt",
    "conout$.ini",
    "con",
    "a/.",
    "a/",
    "x.",
    "folder/ ",
    "folder/a*.ts",
    "foo\u0000bar",
  ]) {
    assert.throws(() => relativePath(bad));
  }
});

test("new file hints explain nested creation without promising an unsafe path", () => {
  assert.match(saveHint("notes.md"), /on save/);
  assert.match(saveHint("src\\world\\water.ts"), /src\/world/);
  assert.match(saveHint("..\\outside.txt"), /inside this work corner/);
});

test("fuzzy search prioritizes file names, boundaries and exact paths", () => {
  const names = [
    "src/sound.gd",
    "sound/readme.md",
    "notes.md",
    "src/sound_old.gd",
    "src/SunOrchard.gd",
    "sound.gd",
  ];
  assert.equal(rank(names, "SOUND.GD")[0], "sound.gd");
  assert.equal(rank(names, "sound")[0], "sound.gd");
  assert.equal(rank(names, "src\\so")[0], "src/sound.gd");
  assert.ok(rank(names, "sogd").includes("src/SunOrchard.gd"));
  assert.deepEqual(rank(names, "zz"), []);
  assert.deepEqual(rank(names, "", 3), names.slice(0, 3));
  const list = Array.from({ length: 20000 }, (_, i) => "code/scripts/test" + i + ".tsx");
  assert.equal(rank(list, "test213.tsx", 12)[0], "code/scripts/test213.tsx");
  assert.equal(rank(list, "scripts", 18).length, 18);
});

test("safe language, go to line and font controls", () => {
  assert.equal(describeLanguage("run.GD"), "gdscript");
  assert.equal(describeLanguage("browser.TSX"), "typescript");
  assert.equal(describeLanguage("__proto__"), "plaintext");
  assert.deepEqual(lineColumn(":3:2"), [3, 2]);
  assert.deepEqual(lineColumn("32"), [32, 1]);
  assert.deepEqual(lineColumn(" 53, 21 "), [53, 21]);
  for (const bad of ["", "0", "12:0", "7px", "1:-1"]) assert.throws(() => lineColumn(bad));
  assert.deepEqual([fontSize(-3), fontSize(14), fontSize(200), fontSize(NaN)], [10, 14, 28, 14]);
});

test("only successful writes advance the saved revision; typing during save stays dirty", () => {
  const rev = new Revision("first", 3);
  const file = { relative: "src/wave.md" };
  assert.equal(rev.dirty(3), false);
  assert.equal(rev.dirty(4), true);
  assert.deepEqual(rev.payload(file, "\ufeffA\r\n水"), {
    relative: file.relative,
    hash: "first",
    text: "\ufeffA\r\n水",
  });
  rev.committed(4, "second");
  assert.equal(rev.dirty(5), true);
  assert.equal(rev.dirty(4), false);
  assert.equal(rev.payload(file, "B").hash, "second");
  assert.deepEqual(rev.payload({ relative: "copy.md" }, "C", true), {
    relative: "copy.md",
    hash: "",
    text: "C",
    create: true,
  });
  const draft = new Revision("", 1, true);
  assert.equal(draft.dirty(1), true);
  assert.equal(draft.payload(file, "").create, true);
});

test("session only restores existing files and never includes file contents", () => {
  const tabs = [
    { file: { relative: "a" }, dirty: false, fresh: false },
    { file: { relative: "new" }, dirty: true, fresh: true, text: "unsaved" },
    { file: { asset: "x", name: "x.md" }, dirty: false, fresh: false },
    { file: null, dirty: false, fresh: false },
  ];
  assert.deepEqual(snapshot(tabs, tabs[2], "light", 16), {
    files: [tabs[0].file, tabs[2].file],
    dirty: true,
    current: 1,
    theme: "light",
    fontSize: 16,
  });
});
test("session changes are deduplicated until an explicit saved-query", async () => {
  const sent = [];
  const fire = new SessionDispatch(async (value) => sent.push(value));
  const state = snapshot([], null, "dark", 14);
  await fire.update(state);
  await fire.update({ ...state });
  await fire.update({ ...state, dirty: true });
  await fire.update({ ...state, dirty: true });
  await fire.update({ ...state, dirty: true }, true);
  assert.deepEqual(
    sent.map((d) => d.dirty),
    [false, true, true],
  );
});
test("failed session delivery can be retried", async () => {
  let first = true;
  const fire = new SessionDispatch(async () => {
    if (first) {
      first = false;
      throw Error("rejected");
    }
  });
  const state = snapshot([], null, "light", 14);
  await assert.rejects(fire.update(state), /rejected/);
  await fire.update(state);
});

test("host port pairs out-of-order responses, events, errors and unknown ids", async () => {
  const sent = [],
    events = [];
  const host = new Host(
    (text) => sent.push(JSON.parse(text)),
    (event) => events.push(event),
  );
  const ready = host.request("ready", {});
  const read = host.request("read", { asset: "1" });
  assert.deepEqual(sent, [
    { id: 1, cmd: "ready" },
    { id: 2, cmd: "read", asset: "1" },
  ]);
  host.receive({ id: 99, ok: false, error: "old" });
  host.receive({ cmd: "open", file: { relative: "a.ts" } });
  host.receive({ id: 2, ok: true, data: { hash: "test" } });
  host.receive({ cmd: "output", text: "ok" });
  host.receive({ id: 1, ok: false, error: "expired" });
  assert.deepEqual(await read, { hash: "test" });
  await assert.rejects(ready, /expired/);
  assert.deepEqual(events, [
    { cmd: "open", file: { relative: "a.ts" } },
    { cmd: "output", text: "ok" },
  ]);
});
test("source pins carry a project-relative cursor through the host port without source text", async () => {
  const queued = [],
    sent = [];
  const host = new Host(
    (text) => sent.push(JSON.parse(text)),
    (event) => queued.push(event),
  );
  const target = { relative: "src/harbor 雨.ts", cursor: { line: 38, column: 6 } };
  const request = host.request("source_pin", target);
  assert.deepEqual(sent, [{ id: 1, cmd: "source_pin", ...target }]);
  host.receive({ id: 1, ok: true, data: {} });
  await request;
  host.receive({ cmd: "open", file: target });
  assert.deepEqual(queued, [{ cmd: "open", file: target }]);
});

test("send failures reject immediately", async () => {
  const host = new Host(
    () => {
      throw new Error("unavailable");
    },
    () => {},
  );
  await assert.rejects(host.request("ready", {}), /unavailable/);
});

test("the native WebView2 port transports literal text and push events", async () => {
  const previous = globalThis.window;
  const webview = new EventTarget();
  const received = [];
  const sent = [];
  globalThis.window = {
    ipc: { postMessage: (body) => sent.push(JSON.parse(body)) },
    chrome: { webview },
  };
  try {
    const host = connect((event) => received.push(event));
    const call = host.request("read", { relative: "sea.md" });
    const text = "</script>\u2028海🌊\n\" ' \u001b[6n";
    webview.dispatchEvent(
      new MessageEvent("message", { data: { id: sent[0].id, ok: true, data: { text } } }),
    );
    webview.dispatchEvent(new MessageEvent("message", { data: { cmd: "saved-query", query: 4 } }));
    assert.deepEqual(await call, { text });
    assert.deepEqual(received, [{ cmd: "saved-query", query: 4 }]);
  } finally {
    globalThis.window = previous;
  }
});

test("approved drafts and explicit query replies use the structured port with literal Unicode, never script", async () => {
  const previous = globalThis.window;
  const webview = new EventTarget();
  const sent = [];
  const draft = {
    file: null,
    hash: "",
    fresh: true,
    cursor: { line: 2, column: 2 },
    active: true,
    text: "\uFEFF</script>\r\n海🌊\u2028\u0000\` ' \"",
  };
  globalThis.window = {
    ipc: { postMessage: (body) => sent.push(JSON.parse(body)) },
    chrome: { webview },
  };
  const push = (data) => webview.dispatchEvent(new MessageEvent("message", { data }));
  try {
    let pending;
    const host = connect((event) => {
      if (event.cmd === "drafts-query")
        pending = host.request("drafts", { query: event.query, items: [draft] });
    });
    const opening = host.request("ready", {});
    push({ id: 1, ok: true, data: { files: [], current: 0, drafts: [draft] } });
    assert.deepEqual((await opening).drafts, [draft]);
    push({ cmd: "saved-query", query: 20 });
    assert.equal(sent.length, 1);
    push({ cmd: "drafts-query", query: 22 });
    assert.deepEqual(sent[1], { id: 2, cmd: "drafts", query: 22, items: [draft] });
    push({ id: 2, ok: true, data: {} });
    await pending;
  } finally {
    globalThis.window = previous;
  }
});

test("match previews preserve literal source text and Unicode around ellipses", () => {
  assert.deepEqual(matchPreview("  <tag> hi", 3, 8), ["", "<tag>", " hi"]);
  const left = " 🌊" + "x".repeat(25);
  const right = "y".repeat(41) + "🌊 and more";
  const [before, hit, after] = matchPreview(left + "sea" + right, left.length + 1, left.length + 4);
  assert.equal(before, "…🌊" + "x".repeat(25));
  assert.equal(hit, "sea");
  assert.equal(after, "y".repeat(41) + "🌊…");
});

test("quick file paths may include a location without confusing digits in a name", () => {
  assert.deepEqual(quickLocation("tide-2026.ts"), { query: "tide-2026.ts" });
  assert.deepEqual(quickLocation("src/港.ts:53:14"), {
    query: "src/港.ts",
    cursor: { line: 53, column: 14 },
  });
  assert.deepEqual(quickLocation("main.rs:75"), { query: "main.rs", cursor: { line: 75, column: 1 } });
  assert.equal(quickLocation("file:0:0").cursor.column, 1);
});
test("session stores only saved file identities and clamped editor locations", () => {
  const ref = { relative: "港.md" };
  const current = { file: ref, fresh: false, dirty: false, cursor: { line: 5, column: 8 } };
  assert.deepEqual(snapshot([current], current, "dark", 16).files, [
    { relative: "港.md", cursor: { line: 5, column: 8 } },
  ]);
  assert.deepEqual(ref, { relative: "港.md" });
  assert.deepEqual(locator({ ...ref, cursor: current.cursor }), ref);
});
