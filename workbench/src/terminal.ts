import { Terminal } from "@xterm/xterm";
import { FitAddon } from "@xterm/addon-fit";
import { SearchAddon } from "@xterm/addon-search";
import "@xterm/xterm/css/xterm.css";
import { button, byId, message, textOf } from "./picker.ts";
import type { Host, Theme } from "./protocol.ts";
import { terminalLinks, type Review } from "./links.ts";

const terminalThemes = {
  light: {
    background: "#fffdf8",
    foreground: "#213939",
    cursor: "#10665d",
    selectionBackground: "#c0e1d9",
    green: "#21654b",
    blue: "#335c8d",
    yellow: "#8d530e",
    red: "#ad383c",
  },
  dark: {
    background: "#17282b",
    foreground: "#e4e8df",
    cursor: "#84d9ba",
    selectionBackground: "#375b5b",
    green: "#86d5b4",
    blue: "#93c4ff",
    yellow: "#ffcb84",
    red: "#ff9486",
  },
};
export const monoFont = 'Cascadia Mono, Cascadia Code, Consolas, "Courier New", monospace';

type ShellState = "idle" | "starting" | "running" | "closing" | "ended";

const inputLimit = 1024 * 1024; // Native PTY request limit, in UTF-8 bytes.

export function terminal(host: Host, restoreFocus: () => void, review: Review) {
  const panel = byId("terminal-panel");
  const holder = byId("terminal");
  const toggleButton = button("terminal-toggle");
  const label = byId("term-state");
  const divider = byId("resize");
  const fit = new FitAddon();
  const search = new SearchAddon({ highlightLimit: 350 });
  const findBox = byId("term-search");
  const query = byId<HTMLInputElement>("term-query");
  const matchCount = byId("term-count");
  let oldHeight = "";
  let enlarged = false;
  let term: Terminal | undefined;
  let state: ShellState = "idle";
  let size = 14;
  let theme: Theme = "light";
  let pendingLayout = 0;
  let columns = 0;
  let rows = 0;
  let fitting = false;
  let retryFit = false;
  let launch = 0;
  let typeahead = "";
  let typeaheadBytes = 0;
  const utf8 = new TextEncoder();
  // Intercept clipboard events before xterm's textarea sends data to the PTY.
  // Ordinary typing, including Enter and shortcut sequences, stays in xterm.
  const pasteDialog = byId<HTMLDialogElement>("term-paste-review");
  const preview = byId("term-paste-preview");
  const trim = byId<HTMLInputElement>("term-paste-trim");
  const send = button("term-paste-submit");
  let clipboard = "";
  function clearPaste() {
    clipboard = "";
    preview.textContent = "";
    if (pasteDialog.open) pasteDialog.close();
  }
  function clearInput() {
    typeahead = "";
    typeaheadBytes = 0;
    clearPaste();
  }
  function chosenPaste() {
    let end = clipboard.length;
    if (trim.checked) while (end && clipboard[end - 1] === "\n") end--;
    return clipboard.slice(0, end);
  }
  function showPaste() {
    const text = chosenPaste();
    preview.textContent = text;
    send.disabled = !text;
    send.textContent = text.endsWith("\n") ? "Paste with Enter" : "Paste";
    byId("term-paste-warning").textContent =
      (text.includes("\n")
        ? "Line breaks can run commands immediately."
        : !text
          ? "Only line breaks were copied."
          : "Check the text before sending it to the shell.") +
      (text.includes("\t") ? " Tabs can trigger completion." : "");
  }
  // Native Escape, hiding the shell, swapping corners or restarting a process
  // must not leave clipboard data or an approval for the next shell.
  pasteDialog.onclose = () => {
    if (!pasteDialog.open) clearPaste();
  };
  window.addEventListener("blur", clearInput);
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) clearInput();
  });
  button("term-paste-cancel").onclick = clearPaste;
  trim.onchange = showPaste;
  send.onclick = () => {
    if (!pasteDialog.open) return;
    const text = chosenPaste();
    clearPaste();
    if (text && state === "running" && term && !panel.hidden && !document.hidden) {
      term.focus();
      // xterm owns newline conversion and the shell's bracketed paste mode.
      term.paste(text);
    }
  };
  holder.addEventListener(
    "paste",
    (event) => {
      const text = event.clipboardData?.getData("text/plain") ?? "";
      const blocked =
        /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(
          text,
        );
      if (!blocked && !/[\r\n\t]/.test(text) && !pasteDialog.open) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      if (state !== "running" || panel.hidden || document.hidden || pasteDialog.open) return;
      if (blocked)
        return message("Paste stopped. Remove hidden controls or text direction marks first.");
      if (text.length > inputLimit || utf8.encode(text).length > inputLimit)
        return message("Paste less than 1 MiB into the terminal at once.");
      clipboard = text.replace(/\r\n?/g, "\n");
      trim.checked = clipboard.endsWith("\n");
      byId("term-paste-options").hidden = !trim.checked;
      showPaste();
      pasteDialog.showModal();
      preview.scrollTop = 0;
    },
    true,
  );
  function status(next: ShellState) {
    if (next !== "running") clearInput();
    state = next;
    label.textContent = {
      idle: "Terminal",
      starting: "Starting shell…",
      running: "Terminal",
      closing: "Stopping shell…",
      ended: "Shell ended",
    }[next];
    button("terminate").hidden = next !== "running";
    button("restart").hidden = next !== "ended";
  }
  function refit() {
    if (!term || panel.hidden || !holder.clientWidth || !holder.clientHeight) return;
    fit.fit();
    if (state !== "running" || fitting) return;
    if (term.cols === columns && term.rows === rows) {
      retryFit = false;
      return;
    }
    // The native resize queue is bounded. Coalesce drags while waiting for
    // an acknowledgement, and only remember sizes accepted by this shell.
    const id = launch;
    const target = { cols: term.cols, rows: term.rows };
    const retrying = retryFit;
    retryFit = false;
    fitting = true;
    host.request("resize", target).then(
      () => {
        if (id !== launch) return;
        fitting = false;
        columns = target.cols;
        rows = target.rows;
        if (term?.cols !== columns || term.rows !== rows) layout();
      },
      (error) => {
        if (id !== launch) return;
        fitting = false;
        if (state !== "running") return;
        if (retrying) return message(textOf(error));
        retryFit = true;
        layout();
      },
    );
  }
  function layout() {
    if (!pendingLayout)
      pendingLayout = requestAnimationFrame(() => {
        pendingLayout = 0;
        refit();
      });
  }
  function createTerminal() {
    term = new Terminal({
      theme: terminalThemes[theme],
      fontFamily: monoFont,
      fontSize: size,
      lineHeight: 1.18,
      cursorBlink: true,
      scrollback: 4000,
      // The bundled search addon uses xterm's decoration API for highlights.
      allowProposedApi: true,
      screenReaderMode: false,
      linkHandler: {
        activate(event) {
          event.preventDefault();
        },
      },
    });
    term.loadAddon(fit);
    term.loadAddon(search);
    search.onDidChangeResults(({ resultIndex, resultCount }) => {
      matchCount.textContent = !query.value
        ? ""
        : resultIndex >= 0
          ? resultIndex + 1 + " / " + resultCount
          : resultCount > 350
            ? "350+"
            : String(resultCount);
    });
    // Consume OSC 8 before xterm can attach an invisible destination to
    // output. The provider reads only characters drawn in the terminal.
    term.parser.registerOscHandler(8, () => true);
    term.registerLinkProvider(terminalLinks(term, review));
    term.open(holder);
    term.onData((text) => {
      if (state === "running") return input(text);
      // xterm takes focus before the PTY handshake. Dropping the first
      // keystrokes could run the *suffix* of a typed command instead.
      if (state !== "starting" || panel.hidden || document.hidden || typeaheadBytes > inputLimit)
        return;
      typeaheadBytes += text.length > inputLimit ? text.length : utf8.encode(text).length;
      if (typeaheadBytes > inputLimit) {
        typeahead = "";
        return message("Startup input exceeded 1 MiB. Nothing was sent. Type again when ready.");
      }
      typeahead += text;
    });
    new ResizeObserver(layout).observe(holder);
    return term;
  }
  function input(text: string) {
    host.request("input", { text }).catch((e) => message(textOf(e)));
  }
  async function start() {
    if (state !== "idle" && state !== "ended") return;
    const id = ++launch;
    fitting = false;
    retryFit = false;
    const shell = term ?? createTerminal();
    if (state === "ended") {
      hideFind(false);
      shell.reset();
    }
    status("starting");
    refit();
    columns = shell.cols;
    rows = shell.rows;
    shell.focus();
    try {
      await host.request("terminal", { cols: columns, rows });
      if (id !== launch || (state as ShellState) !== "starting") return;
      status("running");
      const prefix = typeahead;
      clearInput();
      if (prefix && !panel.hidden && !document.hidden) input(prefix);
      layout();
    } catch (e) {
      if (id !== launch || (state as ShellState) !== "starting") return;
      status("ended");
      message(textOf(e), 5400);
    }
  }
  async function stop() {
    if (state !== "running") return;
    const id = launch;
    status("closing");
    try {
      await host.request("terminate", {});
      if (id === launch) status("ended");
    } catch (error) {
      if (id !== launch || (state as ShellState) !== "closing") return;
      status("running");
      layout();
      message(textOf(error));
    }
  }
  function find(back = false, incremental = false) {
    if (!term) return;
    if (!query.value) {
      search.clearDecorations();
      matchCount.textContent = "";
      return;
    }
    const dark = theme === "dark";
    const options = {
      incremental,
      decorations: {
        matchBackground: dark ? "#703d19" : "#fff1b7",
        activeMatchBackground: dark ? "#ad5a23" : "#ffc66a",
        matchOverviewRuler: "#efaf64",
        activeMatchColorOverviewRuler: "#be572a",
      },
    };
    const matched = back
      ? search.findPrevious(query.value, options)
      : search.findNext(query.value, options);
    if (!matched) matchCount.textContent = "0";
  }
  function hideFind(focus = true) {
    if (findBox.hidden) return;
    findBox.hidden = true;
    if (term) search.clearDecorations();
    if (focus) term?.focus();
  }
  function showFind() {
    if (!term || panel.hidden) return;
    const selection = term.getSelection();
    if (selection && !selection.includes("\n") && selection.length <= 250) query.value = selection;
    findBox.hidden = false;
    query.focus();
    query.select();
    if (query.value) find(false, true);
  }
  function hide() {
    clearInput();
    hideFind(false);
    panel.hidden = true;
    toggleButton.setAttribute("aria-pressed", "false");
    restoreFocus();
  }
  function toggle() {
    if (!panel.hidden) {
      hide();
      return;
    }
    panel.hidden = false;
    toggleButton.setAttribute("aria-pressed", "true");
    if (state === "idle") void start();
    else {
      refit();
      term?.focus();
    }
  }
  function resize(height: number) {
    const limit = byId("work").clientHeight * 0.78;
    expand(false);
    const next = Math.floor(Math.min(limit, Math.max(116, height)));
    divider.setAttribute("aria-valuenow", String(next));
    divider.setAttribute("aria-valuemax", String(Math.floor(limit)));
    panel.style.height = next + "px";
    layout();
  }

  function expand(next: boolean) {
    if (enlarged === next) return;
    if (next) oldHeight = panel.style.height;
    enlarged = next;
    panel.style.height = next ? "78%" : oldHeight;
    const buttonExpand = button("term-expand");
    buttonExpand.setAttribute("aria-pressed", String(next));
    buttonExpand.title = next ? "Restore terminal height" : "Expand terminal";
    buttonExpand.setAttribute("aria-label", buttonExpand.title);
    layout();
  }
  button("term-expand").onclick = () => {
    expand(!enlarged);
    term?.focus();
  };
  button("term-clear").onclick = () => {
    hideFind(false);
    term?.clear();
    term?.focus();
  };
  button("term-find").onclick = showFind;
  button("term-up").onclick = () => find(true);
  button("term-down").onclick = () => find(false);
  button("term-end-find").onclick = () => hideFind();
  query.oninput = () => find(false, true);
  query.onkeydown = (event) => {
    if (event.isComposing) return;
    if (event.key === "Escape") hideFind();
    else if (event.key === "Enter") find(event.shiftKey);
    else return;
    event.preventDefault();
    event.stopPropagation();
  };
  toggleButton.onclick = toggle;
  toggleButton.setAttribute("aria-pressed", "false");
  button("term-hide").onclick = hide;
  button("terminate").onclick = () => void stop();
  button("restart").onclick = () => void start();
  divider.onpointerdown = (e) => divider.setPointerCapture(e.pointerId);
  divider.ondblclick = () => expand(!enlarged);
  divider.onpointermove = (e) => {
    if (divider.hasPointerCapture(e.pointerId))
      resize(panel.getBoundingClientRect().bottom - e.clientY);
  };
  divider.onkeydown = (e) => {
    if (e.key === "ArrowUp" || e.key === "ArrowDown") {
      e.preventDefault();
      resize(panel.clientHeight + (e.key === "ArrowUp" ? 32 : -32));
    }
  };
  return {
    toggle,
    layout,
    showFind,
    focused: () => holder.contains(document.activeElement) || findBox.contains(document.activeElement),
    output: (text: string) => term?.write(text),
    ended: () => status("ended"),
    configure(nextTheme: Theme, nextSize: number) {
      theme = nextTheme;
      size = nextSize;
      if (term) {
        term.options.theme = terminalThemes[theme];
        term.options.fontSize = size;
        layout();
      }
    },
  };
}
