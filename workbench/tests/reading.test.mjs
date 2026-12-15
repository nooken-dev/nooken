import test from "node:test";
import assert from "node:assert/strict";
import { build } from "esbuild";
import { scrollBetween } from "../src/markdown.ts";

test("scroll mapping follows real block heights and clamps both edges", () => {
  const source = [0, 80, 280, 500],
    preview = [0, 34, 165, 700];
  assert.equal(scrollBetween(-1, source, preview), 0);
  assert.equal(scrollBetween(40, source, preview), 17);
  assert.equal(scrollBetween(80, source, preview), 34);
  assert.equal(scrollBetween(180, source, preview), 99.5);
  assert.equal(scrollBetween(99.5, preview, source), 180);
  assert.equal(scrollBetween(900, source, preview), 700);
  assert.equal(scrollBetween(1, [0], [0]), 0);
});

const bundle = await build({
  entryPoints: ["src/reading.ts"],
  bundle: true,
  write: false,
  platform: "node",
  format: "esm",
});
const elements = [];
globalThis.document = {
  querySelectorAll: () => [],
  createElement(tag) {
    assert.ok(
      ["span", "h2", "p", "em", "pre", "code", "li"].includes(tag),
      "unexpected element " + tag,
    );
    elements.push(tag);
    return {
      tag,
      children: [],
      classList: { add() {} },
      addEventListener(key, callback) {
        this[key] = callback;
      },
      append(...nodes) {
        this.children.push(...nodes);
      },
      setAttribute(key) {
        assert.ok(key === "role" || key === "aria-label");
      },
      set src(_url) {
        throw new Error("URL assigned");
      },
      set href(_url) {
        throw new Error("Link assigned");
      },
      set innerHTML(_html) {
        throw new Error("HTML assigned");
      },
    };
  },
  createTextNode(text) {
    return { text };
  },
};
const { renderPart } = await import(
  "data:text/javascript;base64," + Buffer.from(bundle.outputFiles[0].contents).toString("base64")
);

test("raw markup, references, image descriptions and invalid element requests remain inert", () => {
  const text = '<svg onload="unsafe()"><script>unsafe()</script>';
  const raw = renderPart({ kind: "raw", children: [text] });
  assert.equal(raw.tag, "pre");
  assert.equal(raw.children[0].tag, "code");
  assert.equal(raw.children[0].textContent, text);
  const anchor = renderPart({ kind: "link", label: "javascript:unsafe()", children: ["Read"] });
  assert.equal(anchor.tag, "span");
  assert.deepEqual(anchor.children, [{ text: "Read" }]);
  const picture = renderPart({ kind: "image", children: [text] });
  assert.deepEqual(picture.children, [{ text }]);
  assert.deepEqual(renderPart({ kind: "script", children: [text] }), { text: "" });
  assert.equal(renderPart({ kind: "heading", level: 99, children: [text] }).tag, "h2");
  assert.deepEqual(elements, ["pre", "code", "span", "span", "h2"]);
});

test("Ctrl-click offers the real Markdown destination for review while other markup stays inert", () => {
  const calls = [];
  const review = (...args) => calls.push(args);
  const site = renderPart(
    {
      kind: "paragraph",
      children: [
        { kind: "link", label: "https://DOCS.Example:443/api", children: ["A different label"] },
      ],
    },
    review,
  ).children[0];
  assert.equal(site.tag, "span");
  assert.equal(site.title, "Ctrl-click to review https://docs.example/api");
  assert.deepEqual(calls, []);
  site.click({ button: 0 });
  assert.deepEqual(calls, []);
  let prevented = false;
  site.click({
    button: 0,
    ctrlKey: true,
    preventDefault() {
      prevented = true;
    },
  });
  assert.equal(prevented, true);
  assert.deepEqual(calls, [["https://docs.example/api", "Markdown"]]);
  for (const label of [
    "javascript:alert(1)",
    "file:///private",
    "data:text/html,hi",
    "//other",
    "#section",
    "https://user@host",
  ]) {
    assert.equal(renderPart({ kind: "link", label, children: ["Click"] }, review).click, undefined);
  }
  assert.equal(renderPart({ kind: "image", label: "https://image.invalid/" }, review).click, undefined);
  assert.equal(
    renderPart({ kind: "raw", children: ["<a href='https://other.invalid/'>"] }, review).click,
    undefined,
  );
});
