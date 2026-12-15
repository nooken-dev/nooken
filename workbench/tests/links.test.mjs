import test from "node:test";
import assert from "node:assert/strict";
import { setImmediate as tick } from "node:timers/promises";
import { addresses, editorAddress, webAddress, MAX_ADDRESS } from "../src/links.ts";
import { Host } from "../src/protocol.ts";

test("web addresses preserve loopback ports, query strings, fragments and canonical host spelling", () => {
  const cases = new Map([
    ["http://localhost:5173", "http://localhost:5173/"],
    ["HTTP://127.0.0.1:8031/styles?x=3&lang=en#api", "http://127.0.0.1:8031/styles?x=3&lang=en#api"],
    ["http://[::1]:54321/test", "http://[::1]:54321/test"],
    [
      "https://BÜCHER.example:443/../api?q=海#read",
      "https://xn--bcher-kva.example/api?q=%E6%B5%B7#read",
    ],
    ["https://example.invalid/a%20b?email=a@b", "https://example.invalid/a%20b?email=a@b"],
  ]);
  for (const [input, expected] of cases) assert.equal(webAddress(input), expected);
  const prefix = "http://localhost/";
  const exact = prefix.padEnd(MAX_ADDRESS, "x");
  assert.equal(webAddress(exact), exact);
  assert.equal(webAddress(exact + "y"), undefined);
  assert.equal(webAddress(prefix + "海".repeat(500)), undefined, "encoded bytes exceed the limit");
});

test("none of these can become an address through browser normalization", () => {
  for (const text of [
    "",
    "localhost:3000",
    "/help",
    "//example.invalid",
    "https:/example.invalid",
    "http:///host",
    "file:///C:/docs.txt",
    "data:text/html,hello",
    "javascript:alert(1)",
    "ws://localhost",
    "mailto:test@local",
    "https://",
    "http://:1234",
    "http://host:abc",
    "https://host:65536/path",
    "https://host:",
    " https://example.invalid",
    "https://example.invalid ",
    "https://x/a b",
    "https://a/\tb",
    "https://x/a\r\nb",
    "https://x/a\0b",
    "https://x/a\u202eb",
    "https://a/\u200b",
    "https://x/\ud800",
    "https://x/%",
    "https://a/%0A",
    "https://a/%5c",
    "https://a/<img>",
    "http:\\\\localhost:123",
    "https://x/path\\other",
    "https://user@example.invalid",
    "https://user:pass@example.invalid",
    "https://@example.invalid",
    "http://:@example.invalid",
    "http://a%40b.example",
  ])
    assert.equal(webAddress(text), undefined, JSON.stringify(text));
});

test("text links keep balanced punctuation, source offsets and multiple addresses", () => {
  const line = "🪴 Local: (http://[::1]:8173/a?x=1&y=4). [Docs](https://example.invalid/Foo_(bar))";
  const found = [...addresses(line)];
  assert.deepEqual(
    found.map((entry) => entry.url),
    ["http://[::1]:8173/a?x=1&y=4", "https://example.invalid/Foo_(bar)"],
  );
  for (const item of found) assert.equal(line.slice(item.start, item.end), item.url);
  assert.deepEqual(
    [...addresses('url="HTTP://localhost:8555"')].map((r) => r.url),
    ["http://localhost:8555/"],
  );
  for (const input of [
    "javascript:https://example.invalid",
    "ftp://https://example.invalid",
    "wronghttps://host",
    "https://user:secret@host/path",
    "https://host/path\\wrong",
    "https://x/\u200bhidden",
    "http://localhost:4567/" + "x".repeat(8000),
  ])
    assert.deepEqual([...addresses(input)], [], input.slice(0, 50));
});

// The model deliberately has no full-text getter. A cursor lookup must stay
// bounded even when the user has an entire minified file on one source line.
function editor(text, start, end = start, options = {}) {
  const ranges = [
    {
      startLineNumber: 2,
      endLineNumber: options.multi ? 3 : 2,
      startColumn: start + 1,
      endColumn: end + 1,
      isEmpty: () => start === end,
    },
  ];
  return {
    getSelections: () => (options.double ? [...ranges, ...ranges] : ranges),
    getModel: () => ({
      getLineMaxColumn: () => text.length + 1,
      getValueInRange: ({ startColumn, endColumn }) => {
        assert.ok(endColumn - startColumn <= MAX_ADDRESS * 2 + 2);
        return text.slice(startColumn - 1, endColumn - 1);
      },
    }),
  };
}

test("editor resolves only one selected address or the token touching the caret", () => {
  const link = "http://localhost:8383/docs";
  const text = "🪴 Read " + link + " then https://example.invalid/";
  const start = text.indexOf(link);
  const end = start + link.length;
  for (const pos of [start, start + 8, end]) assert.equal(editorAddress(editor(text, pos)), link);
  assert.equal(editorAddress(editor(text, end + 1)), undefined);
  assert.equal(editorAddress(editor(text, text.length)), "https://example.invalid/");
  assert.equal(editorAddress(editor(text, start, end)), link);
  assert.equal(editorAddress(editor(text, 0, end)), undefined);
  assert.equal(editorAddress(editor(text, start, text.length)), undefined);
  assert.equal(editorAddress(editor(text, start, end, { multi: true })), undefined);
  assert.equal(editorAddress(editor(text, start, end, { double: true })), undefined);
  assert.equal(editorAddress({ getModel: () => null, getSelections: () => null }), undefined);
  const long = "x".repeat(125000) + " " + link + " " + "y".repeat(125000);
  assert.equal(editorAddress(editor(long, 125010)), link);
  assert.equal(editorAddress(editor(long, 0, 125010)), undefined);
  const quoted = "const home='" + link + "!';";
  assert.equal(editorAddress(editor(quoted, 12, 12 + link.length + 1)), link + "!");
});

const controls = new Map();
function control(id) {
  if (!controls.has(id))
    controls.set(id, {
      textContent: "",
      open: false,
      hidden: true,
      showModal() {
        this.open = true;
      },
      close() {
        this.open = false;
        this.onclose?.();
      },
      focus() {
        document.activeElement = this;
      },
    });
  return controls.get(id);
}
globalThis.document = {
  getElementById: control,
  querySelectorAll: () => [],
  querySelector: () => (control("link-review").open ? control("link-review") : null),
};
globalThis.window = { setTimeout: () => 0 };
const { linkReview } = await import("../src/review.ts");

test("review requires explicit approval and sends exactly one canonical address on its own host", async () => {
  const sent = [];
  let remembered = 0;
  let refocused = 0;
  const host = new Host(
    (text) => sent.push(JSON.parse(text)),
    () => {},
  );
  const review = linkReview(
    host,
    () => remembered++,
    () => refocused++,
  );
  const dialog = control("link-review");
  const address = control("link-address");
  const paired = control("link-paired");
  const full = control("link-full");
  for (const bad of ["file:///private", "data:text/html,hi", "https://user:pass@test", ""]) {
    review(bad, "Editor");
    assert.equal(dialog.open, false);
    paired.onclick();
  }
  assert.deepEqual(sent, []);
  review("HTTP://LOCALHOST:3000", "Editor");
  assert.equal(dialog.open, true);
  assert.equal(document.activeElement, paired);
  assert.equal(control("link-host").textContent, "localhost:3000");
  assert.equal(address.textContent, "http://localhost:3000/");
  assert.equal(sent.length, 0);
  control("link-cancel").onclick();
  assert.equal(refocused, 1);
  assert.equal(address.textContent, "");
  full.onclick();
  assert.equal(sent.length, 0);

  review("http://[::1]:8080/docs", "Terminal");
  review("https://other.invalid/", "Editor");
  assert.equal(address.textContent, "http://[::1]:8080/docs");
  assert.equal(control("link-source").textContent, "Terminal");
  address.textContent = "https://changed.invalid/";
  paired.onclick();
  paired.onclick();
  assert.equal(dialog.open, false);
  assert.equal(remembered, 1);
  assert.deepEqual(sent, [{ id: 1, cmd: "web_link", url: "http://[::1]:8080/docs", paired: true }]);
  host.receive({ id: 1, ok: true, data: {} });
  await tick();
  review("https://example.invalid/docs", "Markdown");
  full.onclick();
  assert.deepEqual(sent[1], {
    id: 2,
    cmd: "web_link",
    url: "https://example.invalid/docs",
    paired: false,
  });
  host.receive({ id: 2, ok: false, error: "Review declined" });
  await tick();
  assert.equal(control("toast").textContent, "Review declined");
  assert.equal(sent.length, 2);
});
