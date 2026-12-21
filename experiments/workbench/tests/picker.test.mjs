import test from "node:test";
import assert from "node:assert/strict";
import { setImmediate as tick } from "node:timers/promises";
import { relativePath, saveHint } from "../src/core.ts";

// A minimal dialog boundary for the real keyboard and async picker logic.
class Element extends EventTarget {
  constructor(tag) {
    super();
    this.tag = tag;
  }
  children = [];
  classList = { add: () => {}, toggle: () => {} };
  attributes = new Map();
  setAttribute(key, value) {
    this.attributes.set(key, value);
  }
  removeAttribute(key) {
    this.attributes.delete(key);
  }
  append(...elements) {
    for (const element of elements) {
      if (element.tag === "fragment") this.children.push(...element.children);
      else this.children.push(element);
    }
  }
  replaceChildren() {
    this.children.length = 0;
  }
  scrollIntoView() {}
  focus() {}
  select() {}
  showModal() {
    this.open = true;
  }
  close() {
    this.open = false;
    this.dispatchEvent(new Event("close"));
  }
  key(key) {
    this.onkeydown({ key, preventDefault() {} });
  }
  type(value) {
    this.value = value;
    this.oninput();
  }
}
const elements = new Map();
const byId = (name) => {
  if (!elements.has(name)) elements.set(name, new Element(name));
  return elements.get(name);
};
globalThis.document = {
  getElementById: byId,
  querySelectorAll: () => [byId("picker")],
  createElement: (name) => new Element(name),
  createDocumentFragment: () => new Element("fragment"),
};
globalThis.requestAnimationFrame = (fn) => setImmediate(fn);
globalThis.cancelAnimationFrame = (id) => {
  if (id) clearImmediate(id);
};
const { select } = await import("../src/picker.ts");
const input = byId("query"),
  choices = byId("choices"),
  dialog = byId("picker");

test("fresh search results are used even when Enter arrives before the next animation frame", async () => {
  const p = select({
    title: "Find in loaded tabs",
    value: "<tag>",
    search: (text) => ({
      items: [{ name: "hit-" + text, detail: "index.html:8", hit: ["before", text, "after"] }],
    }),
    validate: (text) => text,
  });
  const [title] = choices.children[0].children;
  assert.equal(title.children[1].tag, "mark");
  assert.equal(title.children[1].textContent, "<tag>");
  input.type("🌊");
  input.key("Enter");
  assert.equal(await p, "hit-🌊");
  assert.equal(dialog.open, false);
});
test("project picker waits for its index and wraps around with the arrow keys", async () => {
  let resolve;
  const p = select({
    title: "Files",
    source: () => new Promise((done) => (resolve = done)),
    validate: (text) => text,
  });
  input.key("Enter");
  assert.equal(dialog.open, true);
  resolve({ items: [{ name: "one.md" }, { name: "two.md" }] });
  await tick();
  input.key("ArrowUp");
  assert.equal(choices.children[1].attributes.get("aria-selected"), "true");
  input.key("Enter");
  assert.equal(await p, "two.md");
});
test("an old index reply cannot replace a new path dialog", async () => {
  let resolve;
  const first = select({
    title: "Files",
    source: () => new Promise((done) => (resolve = done)),
    validate: (text) => text,
  });
  dialog.close();
  assert.equal(await first, null);
  const next = select({ title: "Save", accept: "Save", describe: saveHint, validate: relativePath });
  input.type("src/notes/tide.md");
  resolve({ items: [{ name: "old.md" }] });
  await tick();
  assert.equal(choices.children.length, 0);
  assert.match(byId("picker-note").textContent, /src\/notes/);
  input.type("../not-here.md");
  input.key("Enter");
  assert.equal(dialog.open, true);
  input.type("src/notes/tide.md");
  byId("accept").onclick();
  assert.equal(await next, "src/notes/tide.md");
});
