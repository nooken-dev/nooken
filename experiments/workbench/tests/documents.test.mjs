import test from "node:test";
import assert from "node:assert/strict";
import { build } from "esbuild";
import { resolve } from "node:path";
import { setImmediate as tick } from "node:timers/promises";

// Execute the production document controller. Replace only the Monaco model
// and dialog boundaries, and supply a deterministic fake host per test.
const bundle = await build({
  stdin: {
    contents:
      'export {Documents} from "./src/documents.ts";export {snapshot} from "./src/core.ts";export {controls,view,editor} from "./tests/doubles.mjs";',
    resolveDir: process.cwd(),
  },
  platform: "node",
  format: "esm",
  bundle: true,
  write: false,
  plugins: [
    {
      name: "boundaries",
      setup(ctx) {
        ctx.onResolve({ filter: /^(monaco-editor|\.\/picker\.ts)$/ }, () => ({
          path: resolve("tests/doubles.mjs"),
        }));
      },
    },
  ],
});
const { Documents, controls, view, snapshot, editor } = await import(
  "data:text/javascript;base64," + Buffer.from(bundle.outputFiles[0].contents).toString("base64")
);
globalThis.document = { querySelector: () => null };

const a = { relative: "src/a.ts" },
  b = { relative: "b.md" };
const file = (text, hash = "base") => ({ text, hash, name: "a.ts", bytes: text.length });
function setup(request = async () => file("original")) {
  controls.models.clear();
  controls.prompts.length = 0;
  const screen = view();
  const sent = [],
    changed = [];
  const docs = new Documents(
    screen,
    {
      request(cmd, args) {
        sent.push({ cmd, ...args });
        return request(cmd, args);
      },
    },
    (what) => changed.push(what),
  );
  return { docs, screen, sent, changed };
}

test("restores the current tab lazily, preserves cursor and undo on tab changes", async () => {
  const { docs, screen, sent, changed } = setup();
  docs.restore({ files: [a, b], current: 1 });
  await tick();
  assert.deepEqual(sent, [{ cmd: "read", relative: "b.md" }]);
  const original = screen.model;
  screen.position = 28;
  changed.length = 0;
  original.edit("1");
  original.edit("2");
  original.edit("3");
  assert.deepEqual(changed, ["tabs"]);
  docs.activate(docs.tabs[0]);
  await tick();
  docs.activate(docs.tabs[1]);
  assert.equal(screen.model, original);
  assert.equal(screen.position, 28);
  original.edit("original", 1);
  assert.equal(docs.active.dirty, false);
});
test("a delayed read cannot replace a newly selected tab or a closed file", async () => {
  let finish;
  const { docs, screen } = setup((_, f) =>
    f.relative === a.relative
      ? new Promise((resolve) => (finish = resolve))
      : Promise.resolve(file("newer")),
  );
  docs.open(a);
  docs.open(b);
  await tick();
  await docs.close(docs.tabs[0]);
  finish(file("old content"));
  await tick();
  assert.equal(screen.model.getValue(), "newer");
  assert.equal(controls.models.size, 1);
});
test("a slow write only saves its initial edit, and the second save uses the fresh hash", async () => {
  let finish;
  const { docs, sent, screen } = setup(async (cmd) =>
    cmd === "read" ? file("old") : new Promise((resolve) => (finish = resolve)),
  );
  docs.open(a);
  await tick();
  const model = screen.model;
  model.edit("edit");
  const first = docs.save();
  model.edit("more typing");
  finish(file("edit", "v2"));
  assert.equal(await first, true);
  assert.equal(docs.active.dirty, true);
  const second = docs.save();
  assert.deepEqual(sent.at(-1), { cmd: "write", ...a, text: "more typing", hash: "v2" });
  finish(file("more typing", "v3"));
  await second;
  assert.equal(docs.active.dirty, false);
  assert.equal(screen.model, model);
  model.edit("edit", 2);
  assert.equal(docs.active.dirty, true);
});
test("a stale write never retries against new disk content; compare and reload are explicit", async () => {
  let conflict = false;
  const { docs, sent, screen } = setup(async (cmd) => {
    if (cmd === "read") return conflict ? file("external", "v2") : file("original");
    conflict = true;
    throw Error("stale file");
  });
  docs.open(a);
  await tick();
  screen.model.edit("mine");
  assert.equal(await docs.save(), false);
  assert.equal(docs.active.conflict.text, "external");
  assert.equal(sent.filter((e) => e.cmd === "write").length, 1);
  assert.equal(docs.active.revision.hash, "base");
  docs.compare(docs.active);
  docs.uncompare();
  assert.equal(controls.models.size, 1);
  assert.equal(screen.model.getValue(), "mine");
  controls.prompts.push("cancel");
  await docs.reload(docs.active);
  assert.equal(screen.model.getValue(), "mine");
  controls.prompts.push("positive");
  await docs.reload(docs.active);
  assert.equal(screen.model.getValue(), "external");
  assert.equal(docs.active.dirty, false);
});
test("closing a dirty tab allows cancellation and never discards after a failed save", async () => {
  const { docs, screen } = setup(async (cmd) => {
    if (cmd === "read") return file("text");
    throw Error("write failure");
  });
  docs.open(a);
  await tick();
  screen.model.edit("unsaved");
  for (const action of ["cancel", "positive"]) {
    controls.prompts.push(action);
    await docs.close();
    assert.equal(screen.model.getValue(), "unsaved");
  }
  controls.prompts.push("discard");
  await docs.close();
  assert.equal(docs.active.file, null);
  assert.equal(screen.model.getValue(), "");
});
test("a blank scratchpad is saved with exclusive create and never leaks its provisional URI", async () => {
  const { docs, sent, screen } = setup(async () => file("🌊", "created"));
  docs.restore({ files: [], current: 0 });
  screen.model.edit("🌊");
  controls.prompts.push("src/water.ts");
  await docs.save();
  assert.deepEqual(sent, [
    { cmd: "write", relative: "src/water.ts", text: "🌊", create: true, hash: "" },
  ]);
  assert.equal(screen.model.getLanguageId(), "typescript");
  assert.equal(docs.active.dirty, false);
  assert.equal(controls.models.size, 1);
});
test("a draft colliding with a real file stays dirty and cannot overwrite it", async () => {
  const { docs, sent } = setup(async () => {
    throw Error("exists");
  });
  controls.prompts.push("already.txt");
  await docs.newFile();
  assert.equal(docs.active.dirty, true);
  await docs.save();
  await docs.save();
  assert.equal(docs.active.dirty, true);
  assert.equal(sent.length, 2);
  assert.ok(sent.every((req) => req.cmd === "write" && req.create === true && req.hash === ""));
});
test("an asset identifier is used directly and never confused with a project file name", async () => {
  const { docs, sent, screen } = setup();
  docs.open({ asset: "image-caption", name: "caption.md" });
  await tick();
  screen.model.edit("rising tide");
  await docs.save();
  assert.deepEqual(sent, [
    { cmd: "read", asset: "image-caption" },
    { cmd: "write", asset: "image-caption", hash: "base", text: "rising tide" },
  ]);
});
test("a refresh begun before a save cannot replace the acknowledged file", async () => {
  let release;
  const { docs, screen } = setup(async (cmd) => {
    if (cmd === "read")
      return release === undefined
        ? ((release = false), file("saved"))
        : new Promise((resolve) => (release = resolve));
    return file("newer", "v2");
  });
  docs.open(a);
  await tick();
  docs.refresh();
  screen.model.edit("newer");
  await docs.save();
  release(file("saved"));
  await tick();
  assert.equal(screen.model.getValue(), "newer");
  assert.equal(docs.active.revision.hash, "v2");
  assert.equal(docs.active.dirty, false);
});

test("pockets only accept saved project files", async () => {
  const { docs, sent } = setup();
  docs.restore({ files: [], current: 0 });
  assert.equal(docs.canCollect, false);
  await docs.collect();
  docs.open({ asset: "A", name: "beach.md" });
  await tick();
  assert.equal(docs.canCollect, false);
  await docs.collect();
  controls.prompts.push("src/draft.md");
  await docs.newFile();
  assert.equal(docs.canCollect, false);
  await docs.collect();
  assert.equal(sent.filter((m) => m.cmd === "collect").length, 0);
  await docs.save();
  assert.equal(docs.canCollect, true);
  await docs.collect();
  assert.deepEqual(sent.at(-1), { cmd: "collect", relative: "src/draft.md" });
});

test("copying a dirty file requests permission, saves first and only sends its relative path", async () => {
  const { docs, sent, screen } = setup();
  docs.open(a);
  await tick();
  screen.model.edit("tide");
  controls.prompts.push("cancel");
  await docs.collect();
  assert.deepEqual(sent, [{ cmd: "read", ...a }]);
  assert.equal(docs.active.dirty, true);
  controls.prompts.push("positive");
  await docs.collect();
  assert.deepEqual(sent.slice(1), [
    { cmd: "write", hash: "base", text: "tide", ...a },
    { cmd: "collect", ...a },
  ]);
  assert.equal(docs.active.dirty, false);
  assert.equal(docs.collecting, false);
});

test("failed saves, conflicting edits and edits during save cancel collection", async () => {
  let failed = true,
    complete;
  const { docs, sent, screen } = setup(async (cmd) => {
    if (cmd === "read") return file("old");
    if (failed) throw Error("read only");
    return new Promise((resolve) => (complete = resolve));
  });
  docs.open(a);
  await tick();
  screen.model.edit("new");
  controls.prompts.push("positive");
  await docs.collect();
  assert.equal(docs.active.dirty, true);
  failed = false;
  controls.prompts.push("positive");
  const copying = docs.collect();
  await tick();
  screen.model.edit("newer");
  complete(file("new", "v2"));
  await copying;
  assert.equal(docs.active.dirty, true);
  docs.active.conflict = file("external", "v3");
  await docs.collect();
  assert.equal(sent.filter((m) => m.cmd === "collect").length, 0);
  assert.equal(docs.collecting, false);
});

test("a rejected pocket operation keeps the workbench usable", async () => {
  const { docs } = setup(async (cmd) => {
    if (cmd === "collect") throw Error("Pockets are full");
    return file("text");
  });
  docs.open(b);
  await tick();
  await docs.collect();
  assert.equal(controls.notices.at(-1), "Pockets are full");
  assert.equal(docs.collecting, false);
  assert.equal(docs.canCollect, true);
});

test("reopening a closed file reloads its saved contents and restores the previous cursor position", async () => {
  const { docs, screen, sent } = setup();
  docs.open(a);
  await tick();
  screen.position = 47;
  screen.model.edit("not kept");
  controls.prompts.push("discard");
  await docs.close();
  assert.equal(docs.active.file, null);
  docs.reopen();
  await tick();
  assert.deepEqual(docs.active.file, a);
  assert.equal(screen.position, 47);
  assert.equal(screen.model.getValue(), "original");
  assert.equal(sent.length, 2);
  assert.equal(docs.active.dirty, false);
});

test("reopen never restores an intentionally discarded draft or duplicates an open tab", async () => {
  const { docs, sent } = setup();
  controls.prompts.push("draft.md");
  await docs.newFile();
  controls.prompts.push("discard");
  await docs.close();
  docs.reopen();
  assert.equal(sent.length, 0);
  docs.open(a);
  await tick();
  await docs.close();
  docs.open(a);
  await tick();
  docs.reopen();
  assert.equal(sent.length, 2);
  assert.equal(docs.tabs.length, 1);
});

test("search prioritizes the active tab, includes unsaved edits and never requests extra files", async () => {
  const { docs, screen, sent } = setup();
  docs.restore({ files: [a, b, { relative: "unvisited.md" }], current: 0 });
  await tick();
  screen.model.edit("title\n🌊 Tide and tide");
  docs.activate(docs.tabs[1]);
  await tick();
  screen.model.edit("TIDE");
  const result = docs.search("tide");
  assert.equal(result.loaded, 2);
  assert.equal(result.hits.length, 3);
  assert.equal(result.limited, false);
  assert.equal(result.hits[0].tab, docs.tabs[1]);
  assert.equal(result.hits[1].tab, docs.tabs[0]);
  assert.equal(docs.search("tide", 1).hits.length, 1);
  assert.equal(docs.search("tide", 1).limited, true);
  assert.equal(docs.search("").hits.length, 0);
  assert.equal(docs.search(".+").hits.length, 0);
  docs.reveal(result.hits[1]);
  assert.equal(docs.active, docs.tabs[0]);
  assert.equal(screen.selection.startColumn, 4);
  assert.equal(screen.selection.startLineNumber, 2);
  assert.equal(screen.revealed, screen.selection);
  assert.equal(sent.length, 2);
});

test("a stale or closed search target cannot cause selection of unrelated text", async () => {
  const { docs, screen } = setup();
  docs.open(a);
  await tick();
  const result = docs.search("original");
  screen.model.edit("changed externally");
  docs.reveal(result.hits[0]);
  assert.equal(screen.selection, undefined);
  controls.prompts.push("discard");
  await docs.close();
  docs.reveal(result.hits[0]);
  assert.equal(docs.active.file, null);
});

test("a project match opens and selects exactly the saved revision", async () => {
  const { docs, screen } = setup(async () => file("🌊 ocean"));
  await docs.jump("src/ocean.ts", { hash: "base", line: 1, column: 4, endColumn: 9 });
  assert.deepEqual(screen.selection, {
    startLineNumber: 1,
    startColumn: 4,
    endLineNumber: 1,
    endColumn: 9,
  });
  screen.selection = null;
  screen.model.edit("Unsaved draft");
  await docs.jump("src/ocean.ts", { hash: "base", line: 1, column: 4, endColumn: 9 });
  assert.equal(screen.selection, null);
  assert.equal(screen.model.getValue(), "Unsaved draft");
  assert.match(controls.notices.at(-1), /unsaved/);
});
test("disk changes invalidate jump locations and delayed selections never steal focus", async () => {
  let release;
  const { docs, screen } = setup((_, ref) =>
    ref.relative === "z.md"
      ? new Promise((resolve) => (release = resolve))
      : Promise.resolve(file("other", "latest")),
  );
  await docs.jump("a.md", { hash: "old", line: 1, column: 1, endColumn: 5 });
  assert.equal(screen.selection, undefined);
  assert.match(controls.notices.at(-1), /changed/);
  const loading = docs.jump("z.md", { line: 2, column: 4 });
  docs.open(b);
  release(file("delayed"));
  await loading;
  assert.equal(screen.selection, undefined);
  assert.equal(docs.active.path, b.relative);
});
test("history moves between files without adding new visits, and ignores closed tabs", async () => {
  const { docs, screen } = setup();
  docs.restore({ files: [{ ...a, cursor: { line: 6, column: 12 } }, b], current: 0 });
  await tick();
  assert.deepEqual(screen.cursor, { lineNumber: 6, column: 12 });
  docs.open(b);
  await tick();
  screen.setPosition({ lineNumber: 3, column: 9 });
  docs.navigate(false);
  assert.equal(docs.active.path, a.relative);
  assert.deepEqual(screen.cursor, { lineNumber: 6, column: 12 });
  docs.navigate(true);
  assert.equal(docs.active.path, b.relative);
  assert.deepEqual(screen.cursor, { lineNumber: 3, column: 9 });
  await docs.close(docs.tabs[0]);
  docs.navigate(false);
  assert.equal(docs.active.path, b.relative);
});
test("Git comparisons dispose their own models and leave edited tabs untouched", async () => {
  const { docs, screen, sent } = setup();
  docs.open(a);
  await tick();
  screen.model.edit("local edits");
  docs.inspect("a.md", {
    original: "head",
    modified: "index",
    labels: ["HEAD", "Staged"],
    openable: true,
  });
  assert.equal(controls.models.size, 3);
  assert.equal(docs.reviewPath, "a.md");
  assert.equal(docs.canCollect, false);
  assert.equal(await docs.save(), false);
  assert.equal(sent.length, 1);
  docs.uncompare();
  assert.equal(controls.models.size, 1);
  assert.equal(docs.active.dirty, true);
  assert.equal(screen.model.getValue(), "local edits");
});

test("split views share a revision and preserve distinct editor positions", async () => {
  const { docs, screen, sent } = setup(async (cmd) =>
    cmd === "read" ? file("one") : file("two", "next"),
  );
  docs.open(a);
  await tick();
  screen.setPosition({ lineNumber: 8, column: 3 });
  screen.setScrollTop(151);
  const right = view();
  docs.split(right);
  assert.equal(right.model, screen.model);
  right.setPosition({ lineNumber: 500, column: 10 });
  right.setScrollTop(5000);
  right.model.edit("two");
  assert.equal(screen.model.getValue(), "two");
  assert.equal(docs.tabs.length, 1);
  await docs.saveAll();
  assert.equal(sent.filter((entry) => entry.cmd === "write").length, 1);
  assert.equal(docs.active.dirty, false);
  assert.deepEqual(docs.layout(47, true, 0), {
    mode: "split",
    left: 0,
    right: 0,
    focus: 1,
    ratio: 47,
    follow: true,
    aLine: 8,
    aColumn: 3,
    aTop: 151,
    bLine: 500,
    bColumn: 10,
    bTop: 5000,
  });
  docs.swap();
  assert.equal(screen.position, 5000);
  assert.equal(right.position, 151);
  assert.equal(docs.editor, screen);
  docs.join(true);
  assert.equal(screen.position, 151);
  assert.equal(docs.layout(50, true, 0), undefined);
  assert.equal(right.model, null);
  assert.equal(controls.models.size, 1);
});

test("restore each pane by its saved index and position even when the second read wins", async () => {
  let finish;
  const { docs, screen } = setup(async (_cmd, params) =>
    params.relative === a.relative ? new Promise((resolve) => (finish = resolve)) : file("second"),
  );
  const right = view();
  const layout = {
    mode: "split",
    left: 0,
    right: 1,
    focus: 1,
    ratio: 62,
    follow: true,
    aLine: 21,
    aColumn: 5,
    aTop: 310,
    bLine: 64,
    bColumn: 12,
    bTop: 1040,
  };
  docs.restore({ files: [a, b], current: 1, layout });
  docs.split(right, docs.tabs[1], layout);
  await tick();
  assert.equal(screen.model, null);
  assert.equal(right.model.getValue(), "second");
  finish(file("first"));
  await tick();
  assert.equal(docs.editor, right);
  assert.equal(screen.model.getValue(), "first");
  assert.deepEqual(docs.layout(62, true, 0), layout);
  docs.focusPane(0);
  assert.equal(docs.active, docs.tabs[0]);
  assert.equal(docs.layout(62, true, 0).focus, 0);
});

test("two visible files refresh once each, then a clean pane can close without losing the conflicting one", async () => {
  let outside = false;
  const { docs, screen, sent } = setup(async (_cmd, params) =>
    file((outside ? "outside " : "original ") + params.relative, outside ? "modified" : "base"),
  );
  docs.restore({ files: [a, b], current: 0 });
  const right = view();
  docs.split(right, docs.tabs[1]);
  await tick();
  right.model.edit("my draft");
  outside = true;
  docs.refresh();
  await tick();
  assert.equal(sent.length, 4);
  assert.equal(screen.model.getValue(), "outside " + a.relative);
  assert.equal(right.model.getValue(), "my draft");
  assert.equal(docs.active.conflict.text, "outside " + b.relative);
  docs.closeSaved();
  assert.equal(docs.tabs.length, 1);
  assert.equal(screen.model.getValue(), "my draft");
  assert.equal(docs.right, undefined);
  assert.equal(docs.active.dirty, true);
  assert.equal(docs.active.conflict.hash, "modified");
});

test("a saved copy updates both panes without leaving the old model attached", async () => {
  const { docs, screen } = setup(async (cmd) =>
    cmd === "read" ? file("first") : file("first", "next"),
  );
  docs.open(a);
  await tick();
  const right = view();
  docs.split(right);
  controls.prompts.push("notes/new.md");
  assert.equal(await docs.save(docs.active, true), true);
  assert.equal(screen.model, right.model);
  assert.equal(docs.active.path, "notes/new.md");
  assert.equal(controls.models.size, 1);
  assert.equal(docs.active.dirty, false);
});

test("an unsaved split does not serialize file indexes or draft contents", async () => {
  const { docs } = setup();
  docs.open(a);
  await tick();
  const right = view();
  docs.split(right);
  controls.prompts.push("new/note.md");
  await docs.newFile();
  right.model.edit("unsaved content");
  assert.equal(docs.layout(43, true, 0), undefined);
  assert.equal(docs.active.dirty, true);
  assert.equal(docs.tabs.length, 2);
  controls.prompts.push("cancel");
  await docs.close();
  assert.equal(docs.right.editor, right);
  assert.equal(right.model.getValue(), "unsaved content");
  controls.prompts.push("discard");
  await docs.close();
  assert.equal(docs.sideBySide, false);
  assert.equal(docs.active.path, a.relative);
});

test("pinned Markdown follows its own document when the editor changes files", async () => {
  const { docs, screen } = setup(async (_cmd, params) => file(params.relative));
  docs.open(b);
  await tick();
  const note = docs.active;
  docs.markdown(note);
  docs.open(a);
  await tick();
  assert.equal(screen.model.getValue(), a.relative);
  assert.equal(docs.preview.model.getValue(), b.relative);
  assert.deepEqual(docs.layout(49, false, 829), {
    mode: "markdown",
    left: 1,
    right: 0,
    focus: 0,
    ratio: 49,
    follow: false,
    aLine: 1,
    aColumn: 1,
    aTop: 0,
    bLine: 1,
    bColumn: 1,
    bTop: 829,
  });
  await docs.close(note);
  assert.equal(docs.sideBySide, false);
  assert.equal(docs.active.path, a.relative);
});

test("closing a lone duplicated tab disposes its model once and leaves a clean scratch", async () => {
  const { docs, screen } = setup();
  docs.open(a);
  await tick();
  const right = view();
  docs.split(right);
  await docs.close();
  assert.equal(docs.sideBySide, false);
  assert.equal(docs.tabs.length, 1);
  assert.equal(docs.active.file, null);
  assert.equal(screen.model.getValue(), "");
  assert.equal(right.model, null);
  assert.equal(controls.models.size, 1);
});

test("a lazy file receives focus on load without stealing it from a search box", async () => {
  const original = globalThis.document;
  const body = {};
  globalThis.document = { body, activeElement: body, hasFocus: () => true, querySelector: () => null };
  try {
    const { docs, screen } = setup();
    const focused = [];
    screen.focus = () => {
      if (screen.model) focused.push(docs.active.path);
    };
    docs.open(a);
    await tick();
    assert.deepEqual(focused, [a.relative]);
    docs.open(b);
    document.activeElement = { tagName: "INPUT" };
    await tick();
    assert.deepEqual(focused, [a.relative]);
  } finally {
    globalThis.document = original;
  }
});

async function resolving(target = a) {
  const state = {
    disk: file("base"),
    writable: true,
    readable: true,
    beforeWrite: null,
  };
  const result = setup(async (cmd, args) => {
    if (cmd === "read") {
      if (!state.readable) throw Error("Cannot read");
      return state.disk;
    }
    if (cmd === "drafts") return {};
    if (cmd !== "write") throw Error("Unexpected operation");
    if (args.create) return file(args.text, "copy");
    if (state.beforeWrite) await state.beforeWrite();
    if (args.hash !== state.disk.hash) throw Error("Changed on disk");
    if (!state.writable) throw Error("Read only");
    return (state.disk = file(args.text, "saved-" + args.hash));
  });
  const { docs, screen } = result;
  docs.open(target);
  await tick();
  const tab = docs.active;
  screen.model.edit("my draft");
  state.disk = file("external", "other");
  await docs.read(tab);
  docs.compare(tab);
  assert.equal(docs.resolving, true);
  return { ...result, state, tab, writes: () => result.sent.filter((op) => op.cmd === "write") };
}

test("editable conflict uses the live model but cannot save against the disk hash without approval", async () => {
  const { docs, screen, tab, writes } = await resolving();
  const diff = controls.diff;
  assert.equal(diff.options.readOnly, false);
  assert.equal(diff.options.originalEditable, false);
  assert.equal(diff.options.renderMarginRevertIcon, true);
  assert.equal(diff.pair.original.getValue(), "external");
  assert.equal(diff.result.model, screen.model);
  assert.equal(docs.textEditor, diff.result);
  assert.equal(diff.result.focused, true);
  const model = screen.model;
  diff.result.setPosition({ lineNumber: 3, column: 2 });
  diff.result.model.edit("external + draft");
  assert.equal(await docs.save(), false, "regular saves never approve a conflict");
  controls.prompts.push("cancel");
  assert.equal(await docs.saveResult(), false);
  assert.deepEqual(writes(), []);
  assert.equal(docs.resolving, true);
  assert.equal(tab.revision.hash, "base");
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), true);
  assert.deepEqual(writes(), [{ cmd: "write", ...a, text: "external + draft", hash: "other" }]);
  assert.equal(tab.revision.hash, "saved-other");
  assert.equal(tab.conflict, null);
  assert.equal(tab.dirty, false);
  assert.equal(screen.model, model);
  assert.deepEqual(screen.getPosition(), { lineNumber: 3, column: 2 });
  assert.equal(controls.models.size, 1);
  assert.equal(diff.disposed, true);
  model.edit("my draft", 2);
  assert.equal(
    tab.dirty,
    true,
    "undo preserves the original model and only the approved revision is clean",
  );
});

test("another writer during review preserves the draft and requires a new comparison and confirmation", async () => {
  const { docs, tab, writes, state, screen } = await resolving();
  screen.model.edit("combined");
  state.disk = file("later edit", "latest");
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), false);
  assert.equal(docs.comparing, false);
  assert.equal(tab.dirty, true);
  assert.equal(tab.revision.hash, "base");
  assert.equal(tab.conflict.text, "later edit");
  assert.equal(tab.conflict.hash, "latest");
  assert.equal(screen.model.getValue(), "combined");
  assert.equal(await docs.saveResult(), false);
  assert.equal(await docs.save(), false);
  assert.equal(docs.resolving, true);
  assert.equal(controls.diff.pair.original.getValue(), "later edit");
  assert.deepEqual(
    writes().map((op) => op.hash),
    ["other"],
  );
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), true);
  assert.deepEqual(
    writes().map((op) => op.hash),
    ["other", "latest"],
  );
  assert.equal(state.disk.text, "combined");
});

test("editing or changing the reviewed tab while confirmation is pending invalidates approval", async () => {
  const { docs, screen, writes, tab } = await resolving();
  for (const change of ["type", "switch", "reread"]) {
    let approve;
    controls.prompts.push(new Promise((resolve) => (approve = resolve)));
    const pending = docs.saveResult();
    assert.equal(await docs.saveResult(), false, "there is only one pending confirmation");
    if (change === "type") screen.model.edit("changed after confirmation opened");
    if (change === "switch") {
      docs.open(b);
      await tick();
      docs.activate(tab, false);
      docs.compare(tab);
    }
    if (change === "reread") await docs.read(tab);
    approve("positive");
    assert.equal(await pending, false);
    assert.equal(tab.dirty, true);
    assert.equal(tab.model.getValue(), "changed after confirmation opened");
    assert.equal(writes().length, 0);
  }
});

test("typing during an approved write stays dirty and the next ordinary save uses the new hash", async () => {
  const { docs, screen, writes, state, tab } = await resolving({
    asset: "island-note",
    name: "sample.md",
  });
  let finish;
  state.beforeWrite = () => new Promise((resolve) => (finish = resolve));
  controls.prompts.push("positive");
  const pending = docs.saveResult();
  await tick();
  assert.ok(tab.saving);
  screen.model.edit("after submit");
  assert.equal(await docs.saveResult(), false);
  finish();
  assert.equal(await pending, true);
  assert.equal(tab.dirty, true);
  assert.equal(tab.conflict, null);
  state.beforeWrite = null;
  assert.equal(await docs.save(), true);
  assert.deepEqual(writes(), [
    { cmd: "write", asset: "island-note", hash: "other", text: "my draft" },
    { cmd: "write", asset: "island-note", hash: "saved-other", text: "after submit" },
  ]);
});

test("dismissal, undo to an old save point and failed resolution cannot discard local text", async () => {
  const { docs, tab, state, screen, writes } = await resolving();
  const model = screen.model;
  model.edit("base", 1);
  docs.uncompare();
  assert.equal(tab.dirty, true);
  docs.closeSaved();
  assert.equal(docs.active, tab);
  controls.prompts.push("cancel");
  await docs.close(tab);
  assert.equal(docs.active, tab);
  docs.compare(tab);
  state.writable = false;
  state.readable = false;
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), false);
  assert.equal(screen.model, model);
  assert.equal(tab.revision.hash, "base");
  assert.equal(tab.conflict, "unavailable");
  assert.equal(tab.dirty, true);
  assert.match(tab.issue, /Read only/);
  docs.compare(tab);
  assert.equal(docs.resolving, false, "an unavailable snapshot can no longer authorize a replacement");
  await docs.saveAll();
  assert.equal(writes().length, 1);
  state.readable = true;
  await docs.read(tab);
  state.writable = true;
  await docs.saveAll();
  assert.equal(docs.resolving, true);
  assert.equal(writes().length, 1, "Save All cannot approve a conflict");
  controls.prompts.push("positive");
  await docs.close(tab);
  assert.equal(docs.active, tab);
  assert.equal(docs.resolving, true);
  assert.equal(writes().length, 1, "a normal Save on close cannot approve a conflict");
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), true);
  assert.equal(state.disk.text, "base");
});

test("Git inspection never exposes a writable resolution or uses a conflict approval", async () => {
  const { docs, writes, tab } = await resolving();
  docs.inspect("other.ts", { original: "A", modified: "B", labels: ["Base", "Head"], openable: true });
  assert.equal(docs.resolving, false);
  assert.equal(controls.diff.options.readOnly, true);
  assert.equal(controls.diff.options.originalEditable, false);
  assert.equal(controls.diff.options.renderMarginRevertIcon, false);
  assert.equal(await docs.saveResult(), false);
  assert.equal(await docs.save(), false);
  assert.deepEqual(writes(), []);
  docs.uncompare();
  assert.equal(tab.model.getValue(), "my draft");
  assert.equal(controls.models.size, 1);
});
test("switching split panes retires the right review before targeting another file", async () => {
  const { docs, screen, tab, writes } = await resolving();
  const right = view();
  docs.split(right);
  docs.open(b);
  await tick();
  docs.focusPane(0);
  docs.compare(tab);
  assert.equal(docs.resolving, true);
  docs.textEditor.model.edit("merged on left");
  docs.focusPane(1);
  assert.equal(docs.resolving, false);
  assert.equal(docs.textEditor, right);
  assert.equal(await docs.saveResult(), false);
  assert.equal(right.model.getValue(), "external");
  assert.equal(screen.model.getValue(), "merged on left");
  assert.equal(writes().length, 0);
  docs.focusPane(0);
  docs.compare(tab);
  docs.closeSaved();
  assert.equal(docs.active, tab);
  assert.equal(tab.dirty, true);
  assert.equal(screen.model.getValue(), "merged on left");
  assert.equal(controls.models.size, 1);
});

test("saving a conflict as a copy exclusively creates a new file without replacing the original", async () => {
  const { docs, tab, state, writes } = await resolving();
  docs.textEditor.model.edit("my chosen copy");
  controls.prompts.push("src/my-draft.ts");
  assert.equal(await docs.save(tab, true), true);
  assert.equal(docs.comparing, false);
  assert.equal(tab.dirty, false);
  assert.equal(tab.path, "src/my-draft.ts");
  assert.equal(tab.revision.hash, "copy");
  assert.equal(state.disk.text, "external");
  assert.equal(controls.models.size, 1);
  assert.deepEqual(writes(), [
    { cmd: "write", relative: "src/my-draft.ts", text: "my chosen copy", hash: "", create: true },
  ]);
});

test("a conflict cleared by two independent undos still reports the next unsaved edit", async () => {
  const { docs, screen, state, tab, changed } = await resolving();
  docs.uncompare();
  screen.model.edit("base", 1);
  assert.equal(tab.dirty, true);
  state.disk = file("base");
  await docs.read(tab);
  assert.equal(tab.dirty, false);
  changed.length = 0;
  screen.model.edit("new edit");
  assert.equal(tab.dirty, true);
  assert.deepEqual(changed, ["tabs"], "the host sees that the next edit is unsaved");
});

// Draft text is private to a single explicit host request. Ordinary session
// updates and editor navigation must not copy it out of the editor.
const recovered = (fileRef, text, overrides = {}) => ({
  file: fileRef,
  text,
  hash: "base",
  fresh: false,
  active: false,
  cursor: { line: 1, column: 1 },
  ...overrides,
});
const freshDraft = (fileRef, text, overrides = {}) =>
  recovered(fileRef, text, { hash: "", fresh: true, ...overrides });

async function draftsOf(context, query = 7, ready = true) {
  const { docs, sent } = context;
  const before = sent.length;
  await docs.replyDrafts(query, ready);
  const replies = sent.slice(before).filter((item) => item.cmd === "drafts");
  assert.equal(replies.length, 1);
  assert.equal(replies[0].query, query);
  return replies[0];
}

test("a draft query includes hidden, empty new and unnamed tabs exactly once, preserving BOM, EOL and cursors", async () => {
  const context = setup();
  const { docs, screen, sent } = context;
  docs.restore({ files: [], current: 0 });
  screen.model.edit("\uFEFFport 🌊\r\n</script>\r\n");
  screen.setPosition({ lineNumber: 2, column: 3 });
  controls.prompts.push("new/notes.md");
  await docs.newFile();
  screen.setPosition({ lineNumber: 1, column: 1 });
  docs.open({ ...a, cursor: { line: 1, column: 1 } });
  await tick();
  screen.model.edit("project edits");
  screen.setPosition({ lineNumber: 1, column: 8 });
  docs.open(b); // clean
  await tick();
  const asset = { asset: "island-id", name: "notes.md" };
  docs.open(asset);
  await tick();
  screen.model.edit("island edits");
  const right = view();
  docs.split(right);
  screen.setPosition({ lineNumber: 1, column: 4 });
  right.setPosition({ lineNumber: 1, column: 9 });
  docs.remember();
  const session = snapshot(docs.tabs, docs.active, "light", 14);
  assert.equal(session.dirty, true);
  assert.deepEqual(
    session.files.map((entry) => entry.relative || entry.asset),
    [a.relative, b.relative, asset.asset],
  );
  assert.doesNotMatch(JSON.stringify(session), /script|project edits|island edits|new\/notes|drafts/);
  assert.equal(
    sent.some((item) => item.cmd === "drafts"),
    false,
  );
  const packet = await draftsOf(context, 42);
  assert.deepEqual(packet.items, [
    freshDraft(null, "\uFEFFport 🌊\r\n</script>\r\n", { cursor: { line: 2, column: 3 } }),
    freshDraft({ relative: "new/notes.md" }, ""),
    recovered(a, "project edits", { cursor: { line: 1, column: 8 } }),
    recovered(asset, "island edits", { cursor: { line: 1, column: 9 }, active: true }),
  ]);
  right.model.edit("new revision");
  assert.equal(packet.items.at(-1).text, "island edits");
  assert.equal((await draftsOf(context, 43)).items.at(-1).text, "new revision");
  assert.equal(
    sent.some((item) => item.cmd === "write"),
    false,
  );
});

test("conflict drafts keep the original hash and the editable result cursor, without saving or dismissing", async () => {
  const context = await resolving();
  const { docs, writes } = context;
  docs.textEditor.model.edit("combined result");
  docs.textEditor.setPosition({ lineNumber: 1, column: 6 });
  assert.deepEqual((await draftsOf(context)).items, [
    recovered(a, "combined result", { active: true, cursor: { line: 1, column: 6 } }),
  ]);
  assert.equal(docs.resolving, true);
  assert.equal(writes().length, 0);
  docs.textEditor.model.edit("base", 1);
  assert.equal((await draftsOf(context)).items[0].hash, "base");
});

test("cold restoration acknowledges dirty before I/O and never overwrites a restored buffer with the old disk version", async () => {
  let resolveRead;
  const context = setup(async (cmd, args) => {
    if (cmd === "read") return new Promise((done) => (resolveRead = done));
    if (cmd === "write") return file(args.text, "saved");
    return {};
  });
  const { docs, screen, sent } = context;
  const source = "\uFEFFdraft 🌱\r\nnext line\r\n";
  const draft = recovered(a, source, { cursor: { line: 2, column: 3 }, active: true });
  docs.restore({ files: [b, { ...a, cursor: { line: 1, column: 1 } }], current: 0, drafts: [draft] });
  assert.equal(docs.tabs.length, 2, "a restored file replaces its lazy placeholder");
  assert.equal(docs.active.path, a.relative);
  assert.deepEqual(screen.getPosition(), { lineNumber: 2, column: 3 });
  assert.equal(screen.model.getValue(0, true), source);
  assert.equal(snapshot(docs.tabs, docs.active, "dark", 14).dirty, true);
  assert.deepEqual(sent, [{ cmd: "read", ...a }]);
  assert.equal(await docs.save(), false, "cannot write before the disk check");
  const busy = await draftsOf(context);
  assert.deepEqual(busy.items, []);
  assert.match(busy.error, /checking/);
  resolveRead(file("on disk"));
  await tick();
  assert.equal(docs.active.conflict, null);
  assert.equal(docs.active.dirty, true);
  assert.deepEqual((await draftsOf(context)).items, [draft]);
  screen.model.edit("later");
  screen.model.edit(source, 1);
  assert.equal(docs.active.dirty, true, "undo into the recovered model never marks it saved");
  docs.closeSaved();
  assert.equal(docs.tabs.length, 1);
  controls.prompts.push("cancel");
  await docs.close();
  assert.equal(docs.active.dirty, true);
  assert.equal(await docs.save(), true);
  assert.deepEqual(
    sent.filter((item) => item.cmd === "write"),
    [{ cmd: "write", ...a, text: source, hash: "base" }],
  );
  assert.equal(snapshot(docs.tabs, docs.active, "light", 14).dirty, false);
  assert.deepEqual((await draftsOf(context)).items, []);
});

test("changed, deleted and unavailable managed files retain drafts and their exact write authority", async () => {
  const image = { asset: "caption", name: "caption.md" };
  let available = false;
  const context = setup(async (cmd, args) => {
    if (cmd === "read") {
      if (args.asset) {
        if (!available) throw Error("Missing file");
        return file("original caption");
      }
      return file("outside edit", "external");
    }
    if (cmd === "write") return file(args.text, "done");
    return {};
  });
  const { docs, screen, sent } = context;
  docs.restore({
    files: [],
    current: 0,
    drafts: [recovered(a, "my source", { active: true }), recovered(image, "my caption")],
  });
  await tick();
  assert.deepEqual(sent, [
    { cmd: "read", ...a },
    { cmd: "read", asset: image.asset },
  ]);
  const [source, caption] = docs.tabs;
  assert.equal(source.conflict.text, "outside edit");
  assert.equal(caption.conflict, "unavailable");
  assert.match(caption.issue, /Missing/);
  assert.equal(screen.model.getValue(), "my source");
  assert.equal(await docs.save(), false);
  assert.equal(docs.resolving, true);
  docs.activate(caption);
  assert.equal(await docs.save(), false);
  assert.equal(screen.model.getValue(), "my caption");
  assert.deepEqual(
    (await draftsOf(context)).items.map((d) => d.hash),
    ["base", "base"],
  );
  assert.equal(
    sent.some((op) => op.cmd === "write"),
    false,
  );
  available = true;
  await docs.read(caption);
  assert.equal(caption.conflict, null);
  assert.equal(await docs.save(), true);
  assert.deepEqual(sent.at(-1), { cmd: "write", asset: "caption", hash: "base", text: "my caption" });
  docs.activate(source);
  docs.compare(source);
  controls.prompts.push("positive");
  assert.equal(await docs.saveResult(), true);
  assert.deepEqual(sent.at(-1), { cmd: "write", ...a, hash: "external", text: "my source" });
});

test("recovered new files can only create paths explicitly and never replace a colliding file", async () => {
  const context = setup(async (cmd, args) => {
    if (cmd === "write" && args.relative === a.relative) throw Error("Path already exists");
    if (cmd === "write") return file(args.text, "new");
    return {};
  });
  const { docs, sent } = context;
  docs.restore({
    files: [],
    current: 0,
    drafts: [freshDraft(a, "draft"), freshDraft(null, "untitled", { active: true })],
  });
  assert.equal(docs.active.file, null);
  assert.deepEqual(sent, []);
  controls.prompts.push("safe.md");
  assert.equal(await docs.save(), true);
  assert.deepEqual(sent, [
    { cmd: "write", relative: "safe.md", text: "untitled", hash: "", create: true },
  ]);
  docs.activate(docs.tabs[0]);
  assert.equal(await docs.save(), false);
  assert.equal(docs.active.dirty, true);
  assert.equal(docs.active.fresh, true);
  assert.deepEqual(sent.at(-1), { cmd: "write", ...a, text: "draft", hash: "", create: true });
  assert.deepEqual((await draftsOf(context)).items, [freshDraft(a, "draft", { active: true })]);
  controls.prompts.push("discard");
  await docs.close();
  await tick();
  assert.deepEqual((await draftsOf(context)).items, []);
});

test("split layout survives extra drafts and prioritizes the active draft's cursor", async () => {
  const { docs, screen } = setup();
  const layout = {
    mode: "split",
    left: 0,
    right: 1,
    focus: 0,
    ratio: 40,
    follow: true,
    aLine: 1,
    aColumn: 2,
    aTop: 30,
    bLine: 1,
    bColumn: 3,
    bTop: 40,
  };
  const workspace = {
    current: 0,
    files: [a, b],
    layout,
    drafts: [
      recovered(a, "left"),
      recovered(b, "right\nline", { active: true, cursor: { line: 2, column: 2 } }),
      freshDraft(null, "background scratch"),
    ],
  };
  docs.restore(workspace);
  const state = docs.restoredLayout(workspace);
  const right = view();
  docs.split(right, docs.tabs[state.right], state);
  await tick();
  assert.equal(docs.editor, right);
  assert.equal(screen.model.getValue(), "left");
  assert.equal(right.model.getValue(), "right\nline");
  assert.equal(docs.active.dirty, true);
  assert.deepEqual(right.getPosition(), { lineNumber: 2, column: 2 });
  assert.equal(docs.layout(40, true, 0).focus, 1);
  const other = setup();
  const stale = { ...workspace, drafts: [freshDraft(null, "foreground", { active: true })] };
  other.docs.restore(stale);
  assert.equal(other.docs.restoredLayout(stale), undefined);
  assert.equal(other.screen.model.getValue(), "foreground");
});

test("the explicit draft request fails closed on startup, a pending write, a save picker or an inaccessible model", async () => {
  let finish;
  const context = setup(async (cmd) => {
    if (cmd === "write") return new Promise((done) => (finish = done));
    return file("saved");
  });
  const { docs, screen } = context;
  assert.match((await draftsOf(context, 1, false)).error, /opening/);
  docs.open(a);
  await tick();
  screen.model.edit("still saving");
  const writing = docs.save();
  const busy = await draftsOf(context, 2);
  assert.deepEqual(busy.items, []);
  assert.match(busy.error, /save is pending/);
  screen.model.edit("typed after save");
  finish(file("still saving", "recent"));
  await writing;
  assert.deepEqual((await draftsOf(context, 3)).items, [
    recovered(a, "typed after save", { active: true, hash: "recent" }),
  ]);

  let answer;
  controls.prompts.push(new Promise((resolve) => (answer = resolve)));
  const picking = docs.save(docs.active, true);
  assert.match((await draftsOf(context, 4)).error, /save is pending/);
  answer(null);
  await picking;
  const value = screen.model.getValue;
  screen.model.getValue = () => {
    throw Error("sensitive content must not escape");
  };
  const inaccessible = await draftsOf(context, 5);
  assert.deepEqual(inaccessible.items, []);
  assert.match(inaccessible.error, /could not be read/);
  assert.doesNotMatch(inaccessible.error, /sensitive/);
  screen.model.getValue = value;
  assert.equal(docs.active.dirty, true);
  assert.equal((await draftsOf(context, 6)).items[0].text, "typed after save");
});

test("draft quotas use UTF-8 including the BOM and never send a partial batch", async () => {
  const context = setup();
  const { docs, screen } = context;
  docs.restore({
    files: [],
    current: 0,
    drafts: [freshDraft(a, "a", { active: true }), freshDraft(b, "b")],
  });
  const exact = "🌴".repeat(2 * 1024 * 1024);
  screen.model.edit(exact);
  docs.tabs[1].model.edit(exact);
  assert.equal((await draftsOf(context)).items.length, 2, "16 MiB across two 8 MiB files");
  controls.prompts.push("tiny.ts");
  await docs.newFile();
  screen.model.edit("\uFEFF");
  const total = await draftsOf(context);
  assert.match(total.error, /16 MiB/);
  assert.deepEqual(total.items, []);
  docs.tabs[0].model.edit(exact + "x");
  const tooLarge = await draftsOf(context);
  assert.match(tooLarge.error, /8 MiB/);
  assert.deepEqual(tooLarge.items, []);
  docs.tabs[0].model.edit("lone \ud800");
  const invalid = await draftsOf(context);
  assert.match(invalid.error, /Unicode/);
  assert.deepEqual(invalid.items, []);
  assert.equal(
    docs.tabs.every((tab) => tab.dirty),
    true,
  );
});

test("the 65th edited tab blocks the whole draft reply without closing any tabs", async () => {
  const context = setup();
  const { docs } = context;
  docs.restore({
    files: [],
    current: 0,
    drafts: Array.from({ length: 64 }, (_, i) => freshDraft({ relative: i + ".md" }, "")),
  });
  assert.equal((await draftsOf(context)).items.length, 64);
  controls.prompts.push("extra.md");
  await docs.newFile();
  const rejected = await draftsOf(context);
  assert.deepEqual(rejected.items, []);
  assert.match(rejected.error, /64 drafts/);
  assert.equal(docs.tabs.length, 65);
  assert.ok(docs.tabs.every((tab) => tab.dirty));
});

test("invalid recovery batches and a model creation failure never expose a partial ready session", async () => {
  const context = setup();
  const { docs, sent } = context;
  const first = recovered(a, "base draft", { active: true });
  for (const bad of [
    freshDraft({ relative: "../file.md" }, "contents"),
    freshDraft({ relative: "broken-\ud800.md" }, "contents"),
    freshDraft({ relative: "SRC\\A.TS" }, "duplicate"),
    recovered(b, "second active", { active: true }),
    recovered(b, "invalid hash", { hash: "" }),
    freshDraft({ asset: "item", name: "test.md" }, "not allowed"),
    recovered(null, "without file"),
    freshDraft(b, "invalid cursor", { cursor: { line: 0, column: 1 } }),
    freshDraft(b, "lone \udc00"),
  ]) {
    assert.throws(() => docs.restore({ files: [a], current: 0, drafts: [first, bad] }));
    assert.equal(controls.models.size, 0);
    assert.equal(docs.tabs.length, 0);
  }
  const original = editor.createModel;
  try {
    editor.createModel = (text, ...args) => {
      if (text === "fail") throw Error("private");
      return original(text, ...args);
    };
    assert.throws(
      () => docs.restore({ files: [a], current: 0, drafts: [first, freshDraft(b, "fail")] }),
      /could not restore every/,
    );
  } finally {
    editor.createModel = original;
  }
  assert.equal(controls.models.size, 0);
  assert.equal(docs.tabs.length, 0);
  assert.deepEqual(sent, []);
  docs.restore({ files: [a], current: 0, drafts: [first] });
  await tick();
  assert.equal(docs.active.model.getValue(), "base draft");
  assert.equal(docs.active.dirty, true);
});

test("closing or saving a copy while restored disk checks are queued cannot attach stale data", async () => {
  let release;
  const context = setup(async (cmd, args) => {
    if (cmd === "read") return new Promise((done) => (release = done));
    if (cmd === "write") return file(args.text, "copy");
    return {};
  });
  const { docs, sent } = context;
  docs.restore({
    files: [],
    current: 0,
    drafts: [
      recovered(a, "active", { active: true }),
      recovered(b, "queued"),
      recovered({ relative: "third.md" }, "discard"),
    ],
  });
  controls.prompts.push("copy.md");
  assert.equal(await docs.save(docs.tabs[1], true), true);
  controls.prompts.push("discard");
  await docs.close(docs.tabs[2]);
  release(file("old value"));
  await tick();
  assert.deepEqual(
    sent.filter((op) => op.cmd === "read"),
    [{ cmd: "read", ...a }],
  );
  assert.equal(docs.tabs[1].path, "copy.md");
  assert.equal(docs.tabs[1].dirty, false);
  assert.equal(docs.tabs[0].model.getValue(), "active");
});

test("a draft reply never implies approval of a pending conflict confirmation", async () => {
  const context = await resolving();
  const { docs, writes } = context;
  let cancel;
  controls.prompts.push(new Promise((resolve) => (cancel = resolve)));
  const asked = docs.saveResult();
  const packet = await draftsOf(context);
  assert.deepEqual(packet.items, []);
  assert.match(packet.error, /save is pending/);
  cancel("cancel");
  assert.equal(await asked, false);
  assert.equal(writes().length, 0);
  assert.equal((await draftsOf(context)).items[0].hash, "base");
});

test("a failed initial editor bind can retry the same recovery batch without losing draft text", async () => {
  const context = setup();
  const { docs, screen } = context;
  const item = freshDraft(null, "retained", { active: true });
  const workspace = { files: [], current: 0, drafts: [item] };
  const bind = screen.setModel;
  screen.setModel = function (model) {
    if (model) throw Error("failed");
    bind.call(this, model);
  };
  assert.throws(() => docs.restore(workspace), /could not restore/);
  assert.equal(controls.models.size, 0);
  assert.equal(docs.tabs.length, 0);
  screen.setModel = bind;
  docs.restore(workspace);
  assert.equal(screen.model.getValue(), item.text);
  assert.deepEqual((await draftsOf(context)).items, [item]);
});

test("making a source pin confirms its live path and cursor without copying or saving file contents", async () => {
  const { docs, screen, sent } = setup();
  docs.open(a);
  await tick();
  screen.setPosition({ lineNumber: 1, column: 4 });
  controls.prompts.push("cancel");
  await docs.makeSourcePin();
  assert.equal(sent.length, 1);
  assert.match(controls.confirm.body, /src\/a\.ts/);
  assert.match(controls.confirm.body, /line 1, column 4/i);
  assert.match(controls.confirm.body, /live project file/);
  assert.equal(controls.confirm.positive, "Make source pin");
  controls.prompts.push("positive");
  await docs.makeSourcePin();
  assert.deepEqual(sent, [
    { cmd: "read", relative: a.relative },
    { cmd: "source_pin", relative: a.relative, cursor: { line: 1, column: 4 } },
  ]);
  assert.match(controls.notices.at(-1), /Source pin added to pockets/);
  assert.equal(docs.pinning, false);
  assert.equal(docs.active.dirty, false);
  await docs.collect();
  assert.deepEqual(sent.at(-1), { cmd: "collect", relative: a.relative }, "copy remains independent");
});

test("a source pin requires the current saved project model and never writes a draft on its own", async () => {
  const { docs, screen, sent } = setup();
  const blocked = async () => {
    controls.confirm = null;
    await docs.makeSourcePin();
    assert.equal(controls.confirm, null);
    assert.equal(
      sent.every((op) => op.cmd === "read"),
      true,
    );
  };
  docs.restore({ files: [], current: 0 });
  screen.model.edit("scratch");
  await blocked();
  controls.prompts.push("new.ts");
  await docs.newFile();
  screen.setPosition({ lineNumber: 1, column: 1 });
  await blocked();
  docs.open({ asset: "island-caption", name: "caption.md" });
  await tick();
  screen.setPosition({ lineNumber: 1, column: 1 });
  await blocked();
  docs.open(a);
  await blocked(); // still loading
  await tick();
  await blocked(); // no cursor
  screen.setPosition({ lineNumber: 1, column: 2 });
  docs.inspect("b.md", { original: "old", modified: "new", labels: ["A", "B"], openable: true });
  await blocked();
  docs.uncompare();
  screen.model.edit("dirty");
  await blocked();
  assert.match(controls.notices.at(-1), /Save/);
  assert.equal(screen.model.getValue(), "dirty");
  docs.active.conflict = file("elsewhere", "other");
  await blocked();
  docs.compare(docs.active);
  await blocked();
});

test("an approval cannot pin a different cursor, model or tab and repeated gestures send at most one request", async () => {
  const { docs, screen, sent } = setup();
  docs.open(a);
  await tick();
  const tab = docs.active;
  for (const action of ["switch", "move", "edit"]) {
    let finish;
    controls.prompts.push(new Promise((resolve) => (finish = resolve)));
    screen.setPosition({ lineNumber: 1, column: 3 });
    const pending = docs.makeSourcePin();
    assert.equal(docs.pinning, true);
    await docs.makeSourcePin();
    if (action === "switch") {
      docs.open(b);
      await tick();
      docs.activate(tab, false);
    } else if (action === "move") screen.setPosition({ lineNumber: 1, column: 4 });
    else screen.model.edit("new changes");
    finish("positive");
    await pending;
    assert.equal(docs.pinning, false);
    assert.ok(sent.every((op) => op.cmd === "read"));
  }
});

test("a refused pin is reported and the next confirmed request can succeed", async () => {
  let fail;
  const { docs, screen, sent } = setup(async (cmd) => {
    if (cmd === "read") return file("lines");
    if (cmd === "source_pin" && !fail) return new Promise((_, reject) => (fail = reject));
    return {};
  });
  docs.open(b);
  await tick();
  screen.setPosition({ lineNumber: 1, column: 4 });
  controls.prompts.push("positive");
  const first = docs.makeSourcePin();
  await tick();
  await docs.makeSourcePin();
  assert.equal(sent.filter((op) => op.cmd === "source_pin").length, 1);
  fail(Error("Pockets are full."));
  await first;
  assert.equal(docs.pinning, false);
  assert.equal(controls.notices.at(-1), "Pockets are full.");
  controls.prompts.push("positive");
  await docs.makeSourcePin();
  assert.equal(sent.filter((op) => op.cmd === "source_pin").length, 2);
});

test("a pending pin during cold restore overrides the saved cursor once and respects later ordinary opens", async () => {
  let release;
  const { docs, screen } = setup(async () => new Promise((resolve) => (release = resolve)));
  docs.restore({ files: [{ ...a, cursor: { line: 1, column: 1 } }], current: 0 });
  docs.open({ ...a, cursor: { line: 2, column: 4 } });
  release(file("one\ntwo"));
  await tick();
  const position = { lineNumber: 2, column: 4 };
  assert.deepEqual(screen.getPosition(), position);
  assert.deepEqual(screen.revealed, position);
  assert.equal(docs.tabs.length, 1);
  screen.setPosition({ lineNumber: 1, column: 3 });
  docs.open(a);
  release(file("one\ntwo"));
  await tick();
  assert.deepEqual(screen.getPosition(), { lineNumber: 1, column: 3 });
});

test("a live source pin uses the dirty model and cannot discard edits when the disk has changed", async () => {
  let disk = file("first\nsecond");
  const { docs, screen, sent } = setup(async () => disk);
  docs.open(a);
  await tick();
  const model = screen.model;
  model.edit("edited\nhere");
  screen.setPosition({ lineNumber: 1, column: 5 });
  disk = file("replacement", "updated");
  docs.open({ ...a, cursor: { line: 2, column: 2 } });
  assert.deepEqual(
    screen.getPosition(),
    { lineNumber: 2, column: 2 },
    "no network wait for the active buffer",
  );
  await tick();
  assert.equal(screen.model, model);
  assert.equal(screen.model.getValue(), "edited\nhere");
  assert.equal(docs.active.conflict.text, "replacement");
  assert.equal(docs.active.dirty, true);
  assert.deepEqual(screen.revealed, { lineNumber: 2, column: 2 });
  assert.ok(sent.every((op) => op.cmd === "read"));
  docs.navigate(false);
  assert.deepEqual(screen.getPosition(), { lineNumber: 1, column: 5 });
});

test("a cold pin on a recovered buffer navigates immediately and retains unsaved text after disk checks", async () => {
  let release;
  const { docs, screen } = setup(async () => new Promise((done) => (release = done)));
  docs.restore({ files: [a], current: 0, drafts: [recovered(a, "draft\nline", { active: true })] });
  docs.open({ ...a, cursor: { line: 2, column: 2 } });
  assert.deepEqual(screen.getPosition(), { lineNumber: 2, column: 2 });
  release(file("unrelated", "changed"));
  await tick();
  assert.equal(screen.model.getValue(), "draft\nline");
  assert.deepEqual(docs.active.cursor, { line: 2, column: 2 });
  assert.equal(docs.active.dirty, true);
});

test("opening an already-visible source pin focuses its pane and preserves the neighbouring editor", async () => {
  const { docs, screen } = setup();
  docs.open(a);
  await tick();
  const right = view();
  docs.split(right);
  docs.open(b);
  await tick();
  right.model.edit("unsaved neighbour");
  right.setPosition({ lineNumber: 1, column: 3 });
  docs.open({ ...a, cursor: { line: 1, column: 4 } });
  await tick();
  assert.equal(docs.editor, screen);
  assert.deepEqual(screen.getPosition(), { lineNumber: 1, column: 4 });
  assert.equal(right.model.getValue(), "unsaved neighbour");
  assert.deepEqual(right.getPosition(), { lineNumber: 1, column: 3 });
  assert.equal(docs.right.tab.dirty, true);
});

test("stale source-pin positions clamp through Monaco and can resolve farther into a freshly loaded file", async () => {
  let disk = file("a");
  const { docs, screen } = setup(async () => disk);
  docs.open(a);
  await tick();
  const requested = [];
  screen.model.validatePosition = (point) => {
    requested.push(point);
    return { lineNumber: 1, column: 2 };
  };
  docs.open({ ...a, cursor: { line: 32, column: 500 } });
  await tick();
  assert.deepEqual(requested[0], { lineNumber: 32, column: 500 });
  assert.deepEqual(screen.getPosition(), { lineNumber: 1, column: 2 });
  assert.deepEqual(screen.revealed, { lineNumber: 1, column: 2 });
  disk = file("a\nexpanded", "new");
  docs.open({ ...a, cursor: { line: 2, column: 4 } });
  await tick();
  assert.equal(screen.model.getValue(), "a\nexpanded");
  assert.deepEqual(screen.getPosition(), { lineNumber: 2, column: 4 });
  assert.deepEqual(screen.revealed, { lineNumber: 2, column: 4 });
});

test("only the last navigation may move a caret, including rapidly returning to the same tab", async () => {
  for (const action of ["later-pin", "away-back", "search-then-pin", "close"]) {
    let release;
    const { docs, screen } = setup(async (_cmd, ref) =>
      ref.relative === a.relative ? new Promise((done) => (release = done)) : file("elsewhere"),
    );
    const revealed = [];
    screen.revealPositionInCenterIfOutsideViewport = (point) => revealed.push(point);
    const initial = { ...a, cursor: { line: 1, column: 5 } };
    const next = { ...a, cursor: { line: 2, column: 3 } };
    const pending =
      action === "search-then-pin" ? docs.jump(a.relative, { line: 1, column: 2 }) : docs.open(initial);
    if (action === "later-pin" || action === "search-then-pin") docs.open(next);
    if (action === "away-back") {
      docs.open(b);
      await tick();
      docs.open(a);
    }
    if (action === "close") await docs.close();
    release(file("alpha\nbeta"));
    await pending;
    await tick();
    assert.equal(screen.selection, undefined, action);
    if (action === "later-pin" || action === "search-then-pin")
      assert.deepEqual(revealed, [{ lineNumber: 2, column: 3 }], action);
    else assert.deepEqual(revealed, [], action);
  }
});

test("returning to a hidden dirty tab reports outside edits without replacing newer typing", async () => {
  let disk = file("original");
  const context = setup(async (cmd, args) => (args.relative === a.relative ? disk : file("other")));
  const { docs, screen, sent } = context;
  docs.open(a);
  await tick();
  const original = docs.active;
  screen.model.edit("my edit");
  docs.open(b);
  await tick();
  disk = file("outside edit", "new");
  docs.refresh(); // Focus returned to the other file.
  await tick();
  docs.activate(original);
  screen.model.edit("continued typing");
  await tick();
  assert.equal(original.conflict, disk);
  assert.equal(screen.model.getValue(), "continued typing");
  assert.equal(original.dirty, true);
  assert.equal(await docs.save(), false);
  assert.equal(docs.resolving, true);
  assert.equal(
    sent.some((op) => op.cmd === "write"),
    false,
  );
  const [draft] = (await draftsOf(context)).items;
  assert.equal(draft.hash, "base");
  assert.equal(draft.text, "continued typing");
});

test("a delayed save leaves keyboard focus in a terminal or another work corner", async () => {
  const original = globalThis.document;
  const body = {},
    terminal = {},
    target = {};
  let active = true;
  globalThis.document = {
    body,
    activeElement: body,
    hasFocus: () => active,
    querySelector: () => null,
  };
  try {
    let finish;
    const { docs, screen } = setup(async (cmd) =>
      cmd === "write" ? new Promise((resolve) => (finish = resolve)) : file("base"),
    );
    screen.focus = () => {
      document.activeElement = target;
    };
    docs.open(a);
    await tick();
    for (const [next, visible, expected] of [
      [terminal, true, terminal],
      [body, false, body],
      [body, true, target],
    ]) {
      screen.model.edit("new text");
      const saving = docs.save();
      document.activeElement = next;
      active = visible;
      finish({ hash: "saved" });
      assert.equal(await saving, true);
      assert.equal(document.activeElement, expected);
    }
  } finally {
    globalThis.document = original;
  }
});

test("quit stays guarded during undo to the old save point and during a clean Save a copy", async () => {
  for (const copy of [false, true]) {
    let finish;
    const { docs, screen, sent } = setup(async (cmd) => {
      if (cmd === "write") return new Promise((resolve) => (finish = resolve));
      if (cmd === "read") return file("base");
      return {};
    });
    docs.open(a);
    await tick();
    const session = () => snapshot(docs.tabs, docs.active, "light", 14);
    if (copy) controls.prompts.push("copy.ts");
    else screen.model.edit("about to be saved");
    const pending = docs.save(docs.active, copy);
    await tick();
    if (!copy) screen.model.edit("base", 1);
    assert.equal(docs.active.dirty, false, "The model still matches the previous save point.");
    assert.equal(session().dirty, true, "The host must wait for a pending write.");
    await docs.replyDrafts(51, true);
    assert.match(sent.at(-1).error, /save is pending/i);
    finish({ hash: "updated" });
    assert.equal(await pending, true);
    assert.equal(session().dirty, !copy, "An undo during save is now a new edit.");
  }
});

test("history checks both clean and edited tabs against an external writer", async () => {
  let saved = file("first", "base");
  const { docs, screen } = setup(async () => saved);
  docs.open(a);
  await tick();
  screen.setPosition({ lineNumber: 1, column: 2 });
  docs.open(b);
  await tick();
  screen.setPosition({ lineNumber: 1, column: 4 });
  screen.model.edit("my own work");
  saved = file("disk version", "changed");
  docs.navigate(false);
  await tick();
  assert.equal(docs.active.path, a.relative);
  assert.equal(screen.model.getValue(), "disk version");
  docs.navigate(true);
  await tick();
  assert.equal(docs.active.path, b.relative);
  assert.equal(screen.model.getValue(), "my own work");
  assert.equal(docs.active.conflict.hash, "changed");
});

test("automatic recovery compares model versions without encoding on cursor moves", async () => {
  const { docs, screen } = setup();
  docs.open(a);
  await tick();
  assert.equal(docs.recoveryVersion(), "");
  screen.model.edit("initial 🐾");
  const first = docs.recoveryVersion();
  assert.ok(first && !first.includes("initial"));
  screen.setPosition({ lineNumber: 2, column: 3 });
  assert.equal(docs.recoveryVersion(), first);
  screen.model.edit("updated 🐾");
  assert.notEqual(docs.recoveryVersion(), first);
  const items = docs.recoveryItems();
  assert.equal(items.length, 1);
  assert.equal(items[0].text, "updated 🐾");
  assert.deepEqual(items[0].cursor, { line: 2, column: 3 });
  docs.active.reading = true;
  assert.equal(docs.recoveryVersion(), undefined);
  docs.active.reading = false;
  screen.model.edit("original", 1);
  assert.equal(docs.recoveryVersion(), "");
});
