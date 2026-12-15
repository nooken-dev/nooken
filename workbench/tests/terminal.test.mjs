import xterm from "@xterm/xterm";
import test from "node:test";
import assert from "node:assert/strict";
import { build } from "esbuild";
import { setImmediate as tick } from "node:timers/promises";

const mock = `
export const elements=new Map();
export function byId(id){
  if(!elements.has(id)) elements.set(id,{
    hidden:id==="terminal-panel"||id==="term-search",clientWidth:800,clientHeight:200,style:{},
    setAttribute(name,value){this[name]=value;},
    addEventListener(type,run,capture){this[type]={run,capture};},
    open:false,
    showModal(){this.open=true;},
    close(){this.open=false;this.onclose?.();},
    contains(){return false;},
    focus(){},
    select(){},
  });
  return elements.get(id);
}
export const button=byId;
export const state={terminal:null,notices:[]};
export function textOf(error){return error.message;}
export function message(text){state.notices.push(text);}
export class FitAddon{fit(){}}
export class SearchAddon{
  onDidChangeResults(cb){this.cb=cb;}
  findNext(text){state.find=text;this.cb({resultIndex:0,resultCount:2});return true;}
  findPrevious(text){state.find=text;this.cb({resultIndex:1,resultCount:2});return true;}
  clearDecorations(){state.find="";}
}
export class Terminal {
  constructor(options){this.options=options;state.terminal=this;}
  parser={registerOscHandler:(code,cb)=>{this.osc={code,cb};}};
  registerLinkProvider(provider){this.links=provider;}
  cols=100;
  clear(){this.display="";}
  getSelection(){return "output";}
  rows=24;
  display="";
  onData(listener){this.input=listener;}
  paste(text){this.input(text);}
  loadAddon(){}
  focus(){}
  open(){}
  reset(){this.display="";}
  write(chunk){this.display+=chunk;}
}`;

const bundle = await build({
  stdin: {
    contents: 'export {terminal} from "./src/terminal.ts";export {state,elements} from "./picker.ts";',
    resolveDir: process.cwd(),
  },
  platform: "node",
  format: "esm",
  bundle: true,
  write: false,
  plugins: [
    {
      name: "terminal-mock",
      setup(ctx) {
        ctx.onResolve({ filter: /^(?:@xterm\/|\.\/picker\.ts)/ }, () => ({
          path: "terminal-mock",
          namespace: "local",
        }));
        ctx.onLoad({ filter: /.*/, namespace: "local" }, () => ({ contents: mock }));
      },
    },
  ],
});
const { terminal, state, elements } = await import(
  "data:text/javascript;base64," + Buffer.from(bundle.outputFiles[0].contents).toString("base64")
);
globalThis.ResizeObserver = class {
  observe() {}
};
globalThis.requestAnimationFrame = (fn) => setImmediate(fn);
globalThis.window = {
  addEventListener(type, run) {
    this[type] = run;
  },
};
globalThis.document = {
  hidden: false,
  addEventListener(type, run) {
    this[type] = run;
  },
};

test("PTY creation is explicit; toggling, fitting, sending and closing use the host protocol", async () => {
  const sent = [];
  const host = {
    request: async (cmd, args) => {
      sent.push({ cmd, ...args });
      return {};
    },
  };
  const shell = terminal(host, () => {});
  shell.layout();
  shell.configure("dark", 18);
  await tick();
  assert.equal(state.terminal, null);
  assert.equal(sent.length, 0);
  shell.toggle();
  await tick();
  assert.deepEqual(sent, [{ cmd: "terminal", cols: 100, rows: 24 }]);
  assert.equal(state.terminal.options.fontSize, 18);
  state.terminal.input("pwd\r");
  assert.deepEqual(sent.at(-1), { cmd: "input", text: "pwd\r" });
  shell.toggle();
  shell.output("output while hidden\r\n");
  assert.equal(state.terminal.display, "output while hidden\r\n");
  shell.toggle();
  assert.equal(sent.filter((op) => op.cmd === "terminal").length, 1);
  state.terminal.cols = 108;
  shell.layout();
  shell.layout();
  await tick();
  assert.deepEqual(sent.at(-1), { cmd: "resize", cols: 108, rows: 24 });
  assert.equal(sent.filter((op) => op.cmd === "resize").length, 1);
  elements.get("terminate").onclick();
  await tick();
  assert.deepEqual(sent.at(-1), { cmd: "terminate" });
  shell.ended();
  state.terminal.input("do not send");
  assert.equal(sent.filter((op) => op.cmd === "input").length, 1);
  assert.equal(elements.get("restart").hidden, false);
  elements.get("restart").onclick();
  await tick();
  assert.equal(sent.filter((op) => op.cmd === "terminal").length, 2);
});

test("a shell that ends during startup cannot be resurrected by a late acknowledgement", async () => {
  let release;
  const sent = [];
  const shell = terminal(
    {
      request: async (cmd) => {
        sent.push(cmd);
        if (cmd === "terminal") return new Promise((resolve) => (release = resolve));
      },
    },
    () => {},
  );
  elements.get("terminal-panel").hidden = true;
  shell.toggle();
  shell.ended();
  release();
  await tick();
  state.terminal.input("ignored\r");
  assert.deepEqual(sent, ["terminal"]);
});

test("terminal search, resize and scrollback controls stay local", async () => {
  const sent = [];
  const shell = terminal(
    {
      request: async (cmd, args) => {
        sent.push({ cmd, ...args });
        return {};
      },
    },
    () => {},
  );
  elements.get("terminal-panel").hidden = true;
  shell.toggle();
  await tick();
  shell.output("test output");
  shell.showFind();
  assert.equal(state.find, "output");
  assert.equal(elements.get("term-count").textContent, "1 / 2");
  elements.get("term-up").onclick();
  assert.equal(elements.get("term-count").textContent, "2 / 2");
  elements.get("term-expand").onclick();
  assert.equal(elements.get("term-expand")["aria-pressed"], "true");
  elements.get("term-clear").onclick();
  assert.equal(state.terminal.display, "");
  assert.equal(state.find, "");
  assert.deepEqual(
    sent.map((row) => row.cmd),
    ["terminal"],
  );
});

test("only Ctrl-click on a visible terminal URL opens review, including soft wraps and wide cells", async (t) => {
  const sent = [];
  const reviewed = [];
  const shell = terminal(
    { request: async (cmd) => sent.push(cmd) },
    () => {},
    (...args) => reviewed.push(args),
  );
  elements.get("terminal-panel").hidden = true;
  shell.toggle();
  await tick();
  const screen = state.terminal;
  const actual = new xterm.Terminal({ cols: 24, rows: 10, allowProposedApi: true });
  t.after(() => actual.dispose());
  // Use the real xterm parser and cell buffer, with no browser or shell process.
  assert.equal(screen.osc.code, 8);
  actual.parser.registerOscHandler(screen.osc.code, screen.osc.cb);
  screen.buffer = actual.buffer;
  const print = (text) => new Promise((done) => actual.write(text, done));
  function links(line) {
    let result;
    screen.links.provideLinks(line, (value) => {
      result = value ?? [];
    });
    return result;
  }
  await print(
    "海e\u0301   http://localhost:8123/api\r\n" +
      "\x1b[34mhttps://docs.example/\x1b[0m\r\n" +
      "\x1b[8mhttps://hidden.test/\x1b[0m\r\n" +
      "\x1b]8;;https://elsewhere.invalid/secret\x1b\\Read docs\x1b]8;;\x1b\\\r\n" +
      "file:///C:/test\r\n" +
      "http://user@host/\r\n" +
      "https://good.test/\x1b[8mno\x1b[0m",
  );
  assert.deepEqual(reviewed, []);
  const first = links(1)[0];
  assert.deepEqual(first.range, { start: { x: 7, y: 1 }, end: { x: 7, y: 2 } });
  assert.deepEqual(links(2)[0].range, first.range);
  assert.equal(first.text, "http://localhost:8123/api");
  assert.equal(links(3)[0].text, "https://docs.example/");
  for (const row of [4, 5, 6, 7, 8, 9]) assert.deepEqual(links(row), []);
  let prevented = 0;
  const click = {
    button: 0,
    preventDefault() {
      prevented++;
    },
  };
  first.activate(click, first.text);
  first.activate({ ...click, button: 2, ctrlKey: true }, first.text);
  first.activate({ ...click, altKey: true, ctrlKey: true }, first.text);
  screen.options.linkHandler.activate({ ...click, ctrlKey: true }, "https://hidden.invalid/");
  assert.equal(prevented, 1);
  assert.deepEqual(reviewed, []);
  links(2)[0].activate({ ...click, ctrlKey: true }, "https://different.invalid/");
  assert.deepEqual(reviewed, [["http://localhost:8123/api", "Terminal"]]);
  assert.equal(prevented, 2);
  assert.deepEqual(sent, ["terminal"]);
});

async function pasteFixture() {
  const sent = [];
  const shell = terminal({ request: async (cmd, args) => sent.push({ cmd, ...args }) }, () => {});
  document.hidden = false;
  elements.get("terminal-panel").hidden = true;
  shell.toggle();
  await tick();
  const listener = elements.get("terminal").paste;
  assert.equal(listener.capture, true, "the clipboard event is intercepted before xterm");
  function paste(text) {
    let prevented = false,
      stopped = false;
    listener.run({
      clipboardData: {
        getData(type) {
          assert.equal(type, "text/plain");
          return text;
        },
      },
      preventDefault() {
        prevented = true;
      },
      stopImmediatePropagation() {
        stopped = true;
      },
    });
    assert.equal(prevented, stopped, "xterm cannot also submit a reviewed paste");
    return prevented;
  }
  const dialog = elements.get("term-paste-review");
  const preview = elements.get("term-paste-preview");
  const trim = elements.get("term-paste-trim");
  const send = () => elements.get("term-paste-submit").onclick();
  const inputs = () => sent.filter((item) => item.cmd === "input").map((item) => item.text);
  return { sent, shell, paste, dialog, preview, trim, send, inputs };
}

test("multiline terminal paste needs approval and forwards precisely the previewed text to xterm once", async () => {
  const { paste, dialog, preview, inputs, send, trim } = await pasteFixture();
  assert.equal(paste("simple text"), false, "plain one-line paste remains native");
  assert.equal(dialog.open, false);
  state.terminal.input("\r");
  assert.deepEqual(inputs(), ["\r"], "typing Enter still goes to xterm immediately");
  const copied = "样例 <b>plain</b>\r\nsecond\rthird\n\n";
  assert.equal(paste(copied), true);
  assert.equal(dialog.open, true);
  assert.equal(trim.checked, true);
  assert.equal(preview.textContent, "样例 <b>plain</b>\nsecond\nthird");
  assert.match(elements.get("term-paste-warning").textContent, /immediately/);
  assert.equal(paste("another paste"), true);
  assert.equal(preview.textContent, "样例 <b>plain</b>\nsecond\nthird");
  assert.deepEqual(inputs(), ["\r"]);
  trim.checked = false;
  trim.onchange();
  assert.equal(preview.textContent, "样例 <b>plain</b>\nsecond\nthird\n\n");
  assert.match(elements.get("term-paste-submit").textContent, /Enter/);
  send();
  send();
  assert.equal(dialog.open, false);
  assert.equal(preview.textContent, "");
  assert.deepEqual(inputs(), ["\r", "样例 <b>plain</b>\nsecond\nthird\n\n"]);
  paste("one trailing line\r\n");
  assert.equal(trim.checked, true);
  assert.equal(preview.textContent, "one trailing line");
  send();
  assert.equal(inputs().at(-1), "one trailing line");
  paste("\tindented");
  assert.match(elements.get("term-paste-warning").textContent, /completion/);
  assert.equal(elements.get("term-paste-options").hidden, true);
  elements.get("term-paste-cancel").onclick();
  assert.equal(preview.textContent, "");
  assert.equal(inputs().length, 3);
});

test("Escape, switching work corners, hiding or replacing the shell retires a pending terminal paste", async () => {
  const { paste, shell, dialog, preview, send, inputs } = await pasteFixture();
  for (const action of ["close", "blur", "hidden", "hide", "restart"]) {
    paste("first\nsecond");
    assert.equal(dialog.open, true);
    if (action === "close") dialog.close();
    if (action === "blur") window.blur();
    if (action === "hidden") {
      document.hidden = true;
      document.visibilitychange();
      document.hidden = false;
    }
    if (action === "hide") {
      shell.toggle();
      shell.toggle();
    }
    if (action === "restart") {
      shell.ended();
      elements.get("restart").onclick();
      await tick();
    }
    assert.equal(dialog.open, false, action);
    assert.equal(preview.textContent, "", action);
    send();
    assert.deepEqual(inputs(), [], action);
  }
});

test("hidden terminal controls and oversized multiline clipboard content never reach the shell", async () => {
  const { paste, dialog, preview, send, inputs } = await pasteFixture();
  for (const text of [
    "a\x1b[201~b",
    "a\u0003b",
    "\u202eabc",
    "\u2066abc",
    "\x7f",
    "a\x08b",
    "x\u2028y",
    "一".repeat(350000) + "\n",
  ]) {
    assert.equal(paste(text), true);
    assert.equal(dialog.open, false);
    assert.equal(preview.textContent, "");
  }
  paste("\n\n");
  assert.equal(elements.get("term-paste-submit").disabled, true);
  send();
  assert.deepEqual(inputs(), []);
});

function startingShell() {
  const starts = [],
    inputs = [];
  const shell = terminal(
    {
      request: async (cmd, args) => {
        if (cmd === "terminal")
          return new Promise((resolve, reject) => starts.push({ resolve, reject }));
        if (cmd === "input") inputs.push(args.text);
        return {};
      },
    },
    () => {},
  );
  elements.get("terminal-panel").hidden = true;
  document.hidden = false;
  shell.toggle();
  return { shell, starts, inputs, term: state.terminal };
}

test("typing through shell startup sends the whole command in order, never only a suffix", async () => {
  const { starts, inputs, term } = startingShell();
  term.input("echo");
  term.input(" 🌱 ");
  assert.deepEqual(inputs, []);
  starts[0].resolve();
  await tick();
  term.input("sample");
  term.input("\r");
  assert.deepEqual(inputs, ["echo 🌱 ", "sample", "\r"]);
});

test("startup input expires on unfocus, hiding, failure or replacement of a shell", async () => {
  for (const action of ["blur", "hidden", "toggle", "failure", "ended"]) {
    const { shell, starts, inputs, term } = startingShell();
    term.input("from previous context\r");
    if (action === "blur") window.blur();
    if (action === "hidden") {
      document.hidden = true;
      document.visibilitychange();
      document.hidden = false;
    }
    if (action === "toggle") {
      shell.toggle();
      shell.toggle();
    }
    if (action === "failure" || action === "ended") {
      if (action === "failure") {
        starts[0].reject(new Error("Unavailable"));
        await tick();
      } else shell.ended();
      elements.get("restart").onclick();
    }
    term.input("new");
    starts[0].resolve();
    await tick();
    if (starts.length === 2) {
      assert.deepEqual(inputs, [], "A late reply must not authorize the replacement shell.");
      starts[1].resolve();
      await tick();
    }
    assert.deepEqual(inputs, ["new"], action);
  }
});

test("oversized UTF-8 typeahead is never sent as a partial command", async () => {
  const { starts, inputs, term } = startingShell();
  term.input("partial ");
  term.input("🌱".repeat(262144));
  term.input("\r");
  starts[0].resolve();
  await tick();
  assert.deepEqual(inputs, []);
  assert.match(state.notices.at(-1), /1 MiB/);
});

test("PTY resizes coalesce and a busy host cannot leave a rejected size cached", async () => {
  const requests = [];
  const shell = terminal(
    {
      request: async (cmd, args) => {
        if (cmd === "resize")
          return new Promise((resolve, reject) => requests.push({ ...args, resolve, reject }));
        return {};
      },
    },
    () => {},
  );
  elements.get("terminal-panel").hidden = true;
  shell.toggle();
  await tick();
  const term = state.terminal;
  for (const cols of [90, 80, 70]) {
    term.cols = cols;
    shell.layout();
    await tick();
  }
  assert.equal(requests.length, 1);
  requests[0].resolve();
  await tick();
  await tick();
  const busy = new Error("The shell is busy. Please try again.");
  requests[1].reject(busy);
  await tick();
  await tick();
  assert.deepEqual(
    requests.map((r) => r.cols),
    [90, 70, 70],
  );
  requests[2].reject(busy);
  await tick();
  await tick();
  assert.equal(requests.length, 3, "Only one automatic retry.");
  assert.equal(state.notices.at(-1), busy.message);
  shell.layout();
  await tick();
  assert.equal(requests[3].cols, 70);
  requests[3].resolve();
  await tick();
  shell.layout();
  await tick();
  assert.equal(requests.length, 4);
});
