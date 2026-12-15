import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createContext, runInContext } from "node:vm";
import { setImmediate as tick } from "node:timers/promises";

// Unit-level exercise of the bundled language services. These contexts have
// no DOM, file APIs, HTTP client, IPC, or permission to compile dynamic code.
async function harness(name) {
  const replies = [];
  const events = new EventTarget();
  const scope = createContext(
    {
      addEventListener: events.addEventListener.bind(events),
      removeEventListener: events.removeEventListener.bind(events),
      console,
      crypto,
      TextEncoder,
      TextDecoder,
      URL,
      URLSearchParams,
      btoa,
      atob,
      setTimeout,
      clearTimeout,
      queueMicrotask,
      performance,
      structuredClone,
      navigator: { language: "en", userAgent: "unit-test" },
      location: { href: "http://workbench.localhost/" + name + ".worker.js" },
      postMessage: (message) => replies.push(message),
    },
    { codeGeneration: { strings: false, wasm: false } },
  );
  scope.self = scope;
  const bytes = await readFile("dist/" + name + ".worker.js", "utf8");
  runInContext(bytes, scope, { filename: name + ".worker.js" });
  scope.onmessage({ data: "ignore" });
  if (name !== "editor") {
    scope.onmessage({
      data: {
        languageId: name,
        languageSettings: { validate: true },
        options: { validate: true },
        compilerOptions: { allowJs: true, target: 99 },
        extraLibs: {},
        enableSchemaRequest: false,
      },
    });
  }
  let serial = 0;
  async function rpc(method, ...args) {
    const req = String(++serial);
    scope.onmessage({ data: { type: 0, vsWorker: 1, channel: "default", method, req, args } });
    await tick();
    const reply = replies.find((row) => row.seq === req);
    assert.ok(reply, "No reply to " + method);
    assert.ok(!reply.err, reply.err?.message);
    return reply.res;
  }
  await rpc("$initialize", 1);
  assert.equal(await rpc("$ping"), "pong");
  return async (text, method, ...args) => {
    const url = "file:///project/fixture." + name;
    await rpc("$acceptNewModel", { url, lines: text.split("\n"), EOL: "\n", versionId: 1 });
    return rpc("$fmr", method, [url, ...args]);
  };
}

test("standalone editor worker boots and replies", async () => {
  await harness("editor");
});
test("TypeScript worker diagnoses a syntactically invalid file", async () => {
  const call = await harness("ts");
  const problems = await call("const x: = ;", "getSyntacticDiagnostics");
  assert.ok(problems.length);
});
test("CSS worker returns a real color swatch", async () => {
  const call = await harness("css");
  const colors = await call("body { color: #FFAA44; }", "findDocumentColors");
  assert.equal(colors[0].color.red, 1);
});
test("JSON worker reports invalid JSON", async () => {
  const call = await harness("json");
  assert.ok((await call('{"missing":}', "doValidation")).length);
});
test("HTML worker recognizes document headings", async () => {
  const call = await harness("html");
  const symbols = await call("<section><p>Bay</p></section>", "findDocumentSymbols");
  assert.equal(symbols[0].name, "section");
});
test("page has local entry points, unique IDs and a closed network policy", async () => {
  const html = await readFile("dist/index.html", "utf8");
  assert.match(html, /script defer src="\.\/app.js"/);
  assert.match(html, /connect-src 'none'/);
  assert.match(html, /worker-src 'self'/);
  assert.doesNotMatch(html, /<iframe|(?:src|href)="(?:http:|https:|\/\/)|\son\w+=/i);
  const ids = [...html.matchAll(/\sid="([^"]+)"/g)].map((m) => m[1]);
  assert.equal(ids.length, new Set(ids).size);
  for (const file of [
    "main",
    "documents",
    "editor",
    "picker",
    "terminal",
    "explore",
    "panes",
    "reading",
  ]) {
    const source = await readFile("src/" + file + ".ts", "utf8");
    for (const match of source.matchAll(/\b(?:byId(?:<\w+>)?|button)\("([\w-]+)"\)/g)) {
      assert.ok(ids.includes(match[1]), "Missing #" + match[1]);
    }
  }
});

test("the shipped toolbar distinguishes a source pin from copying a file", async () => {
  const html = await readFile("dist/index.html", "utf8");
  const button = html.match(/<button\s+id="source-pin"[\s\S]*?<\/button>/)?.[0];
  assert.ok(button);
  assert.match(button, /aria-label="Make source pin"/);
  assert.match(button, /aria-keyshortcuts="Control\+Alt\+P"/);
  assert.match(button, /title="[^"]*Ctrl\+Alt\+P[^"]*shortcut[^"]*live project file"/);
  assert.match(button, /<use href="#i-pin"/);
  assert.match(html, /id="collect"[^>]*aria-label="Copy to pockets"/);
});

// Run the shipped worker with no network, filesystem, DOM, IPC or code generation.
async function markdown() {
  let reply;
  const scope = createContext(
    {
      postMessage: (value) => {
        reply = structuredClone(value);
      },
    },
    { codeGeneration: { strings: false, wasm: false } },
  );
  scope.self = scope;
  runInContext(await readFile("dist/markdown.worker.js", "utf8"), scope, {
    filename: "markdown.worker.js",
  });
  return (text) => {
    reply = undefined;
    scope.onmessage({ data: { text, id: 7 } });
    assert.equal(reply.id, 7);
    return reply;
  };
}

test("Markdown worker keeps source lines, nested formats, task states, tables and literal code", async () => {
  const parse = await markdown();
  const report = [
    "# Harbour &amp; tide",
    "",
    "Hello **sea** and `salt`.",
    "",
    "- [x] Scan",
    "- [ ] Print",
    "",
    "|Day|Birds|",
    "|---|---:|",
    "|Mon|21|",
    "",
    "```ts",
    "let a = 3 < 5",
    "```",
  ].join("\r\n");
  const output = parse(report);
  assert.deepEqual(
    output.blocks.map((row) => row.line),
    [1, 3, 5, 8, 12],
  );
  const [heading, para, list, table, code] = output.blocks.map((row) => row.content);
  assert.deepEqual(heading, { kind: "heading", level: 1, children: ["Harbour & tide"] });
  assert.equal(para.children[1].kind, "strong");
  assert.equal(para.children[3].kind, "code");
  assert.deepEqual(
    list.children.map((row) => row.checked),
    [true, false],
  );
  assert.equal(table.children[1].children[1].align, "right");
  assert.equal(code.kind, "fence");
  assert.equal(code.label, "ts");
  assert.deepEqual(code.children, ["let a = 3 < 5"]);
});

test("Markdown worker emits inert text for HTML and descriptions for images", async () => {
  const parse = await markdown();
  const output = parse(
    '<script>window.injected=1</script>\n\n![Map](https://example.invalid/photo.png)\n\n[Page](javascript:blocked)\n\n<video src="file:///no.mp4"></video>',
  );
  const [raw, image, link] = output.blocks.map((row) => row.content);
  assert.equal(raw.kind, "raw");
  assert.equal(raw.children[0], "<script>window.injected=1</script>");
  assert.deepEqual(image.children, [{ kind: "image", children: ["Map"] }]);
  assert.equal(link.children[0].kind, "link");
  assert.doesNotMatch(
    JSON.stringify(output),
    /"(?:href|src|style|onclick)"\s*:|https:\/\/example.invalid/,
  );
});

test("Markdown worker limits source size and deep structures and accepts another document after failure", async () => {
  const parse = await markdown();
  assert.match(parse("x".repeat(512 * 1024 + 1)).issue, /large/);
  assert.match(parse("> ".repeat(80) + "Deep").issue, /complex/);
  assert.equal(parse("# Next").blocks[0].content.kind, "heading");
});

test("Markdown assets use no dynamic document sinks or remote code", async () => {
  for (const file of ["reading", "markdown.worker", "markdown", "links", "review"]) {
    const source = await readFile("src/" + file + ".ts", "utf8");
    assert.doesNotMatch(
      source,
      /innerHTML|outerHTML|insertAdjacentHTML|DOMParser|document\.write|\.href\s*=|\.src\s*=|\bfetch\(|\beval\(|new Function|importScripts/,
    );
  }
  assert.match(await readFile("dist/THIRD_PARTY.txt", "utf8"), /\nmarked\n/);
});

test("Markdown references preserve full addresses or omit the destination without clipping", async () => {
  const parse = await markdown();
  const address = "https://site.invalid/" + "section/".repeat(60) + "end";
  const result = parse("[first](" + address + ")\n\n[long](" + address + "a".repeat(4096) + ")");
  assert.equal(result.blocks[0].content.children[0].label, address);
  assert.equal(result.blocks[1].content.children[0].label, undefined);
});
