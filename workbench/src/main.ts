import { editor as ed, languages, MarkerSeverity } from "monaco-editor";
import { connect, type FileRef, type Push, type Theme } from "./protocol.ts";
import { appearance, createEditor } from "./editor.ts";
import { Documents, type SearchHit, Tab } from "./documents.ts";
import { button, byId, choose, message, select, textOf } from "./picker.ts";
import { projectTools } from "./explore.ts";
import {
  fontSize,
  lineColumn,
  locator,
  matchPreview,
  quickLocation,
  SessionDispatch,
  shortcutNumber,
  snapshot,
} from "./core.ts";
import { terminal } from "./terminal.ts";
import { editorAddress } from "./links.ts";
import { linkReview } from "./review.ts";
import { panes } from "./panes.ts";
import { Recovery } from "./recovery.ts";
import { typingSounds } from "./typing.ts";
import "./shell.css";
import "./reading.css";

const primary = createEditor();
const host = connect(receive);
const documents = new Documents(primary, host, changed, updateCursor);
const followTyping = typingSounds(() => host.typingPulse());
let typingEnabled = false;
function syncTyping() {
  followTyping(
    typingEnabled && ready && documents.active?.model && !documents.reviewPath
      ? documents.textEditor
      : undefined,
  );
}
const tools = projectTools(host, documents);
const reviewLink = linkReview(
  host,
  () => sendSession(),
  () => documents.focus(),
);
const panel = terminal(host, () => documents.focus(), reviewLink);
const dispatch = new SessionDispatch((data) => host.request("session", data));
const settings = byId<HTMLDialogElement>("settings");
const tabs = byId("tabs");
const wrap = byId<HTMLInputElement>("wrap");
const protection = byId<HTMLInputElement>("recovery");
let stopRecovery = () => {};

function setRecovery(enabled: boolean) {
  stopRecovery();
  protection.checked = enabled;
  const report = (note: string, warning = false) => {
    const state = byId("recovery-state");
    state.classList.toggle("warning", warning);
    state.textContent = note;
    if (warning) message(note, 8000);
  };
  report(enabled ? "Ready for this corner" : "");
  if (!enabled) return;
  const recovery = new Recovery({
    version: () => documents.recoveryVersion(),
    items: () => documents.recoveryItems(),
    keep: (items) => host.request("checkpoint", { items }),
    report,
  });
  const tick = () => void recovery.tick(performance.now());
  tick();
  const timer = window.setInterval(tick, 1000);
  stopRecovery = () => {
    clearInterval(timer);
    recovery.stop();
  };
}
const pendingOpen: FileRef[] = [];
let ready = false,
  theme: Theme = "light",
  size = 14;
let statusTimer = 0;
let pendingQuery: number | undefined;
const views = panes(
  documents,
  sendSession,
  updateCursor,
  () => tools.narrowSelection(),
  updateStatus,
  reviewLink,
);

function sendSession(force = false, query?: number) {
  if (!ready) {
    if (query !== undefined) pendingQuery = query;
    return;
  }
  documents.remember();
  const data = snapshot(documents.tabs, documents.active, theme, size);
  data.wrap = wrap.checked;
  data.layout = views.snapshot();
  // A quit request must wait for its own snapshot. A tab update may already
  // be on the way to the host when the player closes the game.
  const sent =
    query === undefined ? dispatch.update(data, force) : host.request("session", { ...data, query });
  sent.catch((error) => message(textOf(error)));
}
function openIncoming(file: FileRef) {
  if ("relative" in file && file.cursor) {
    tools.narrowSelection();
    if (views.expanded()) views.toggleReading();
  }
  documents.open(file);
}

function receive(event: Push) {
  switch (event.cmd) {
    case "typing":
      typingEnabled = event.enabled === true;
      syncTyping();
      break;
    case "open":
      if (!ready) pendingOpen.push(event.file);
      else openIncoming(event.file);
      break;
    case "output":
      panel.output(event.text);
      break;
    case "ended":
      panel.ended();
      break;
    case "select_for_chat":
      if (ready) void codex();
      break;
    case "saved-query":
      sendSession(true, event.query);
      break;
    case "drafts-query":
      documents.replyDrafts(event.query, ready).catch((error) => message(textOf(error)));
      break;
    case "focus":
      if (!ready) return;
      requestAnimationFrame(() => {
        views.layout();
        panel.layout();
        documents.refresh();
        if (!panel.focused() && !tools.focused() && !views.expanded()) documents.focus();
      });
      break;
  }
}

function syncPreferences() {
  appearance(primary, theme, size, wrap.checked);
  views.preferences(size, wrap.checked);
  documents.resizeComparison(size);
  const ui = Math.max(12, Math.min(16, Math.round(13 + (size - 14) * 0.32)));
  document.documentElement.style.setProperty("--ui-size", ui + "px");
  button("light").setAttribute("aria-pressed", String(theme === "light"));
  button("dark").setAttribute("aria-pressed", String(theme === "dark"));
  button("smaller").disabled = size <= 10;
  button("larger").disabled = size >= 28;
  byId("font-value").textContent = size + " px";
  panel.configure(theme, size);
  sendSession();
}

function titleFor(tab: Tab) {
  if (!tab.file || !documents.tabs.some((other) => other !== tab && other.label === tab.label))
    return tab.label;
  if ("asset" in tab.file) return tab.label + " · object";
  return tab.label + " · " + (tab.path.split("/").slice(-2, -1)[0] || ".");
}

function renderTabs() {
  let active: HTMLElement | null = null;
  const fragment = document.createDocumentFragment();
  const scroll = tabs.scrollLeft;
  for (const tab of documents.tabs) {
    const chosen = tab === documents.active;
    const wrapper = document.createElement("div");
    const companion =
      !chosen && [documents.left.tab, documents.right?.tab, documents.preview].includes(tab);
    wrapper.className =
      "tab" + (chosen ? " active" : "") + (companion ? " companion" : "") + (tab.dirty ? " dirty" : "");
    wrapper.classList.toggle("attention", !!tab.conflict || !!tab.issue);
    const selectTab = document.createElement("button");
    selectTab.type = "button";
    selectTab.className = "select-tab";
    selectTab.setAttribute("role", "tab");
    selectTab.setAttribute("aria-controls", documents.editor === primary ? "editor" : "other-editor");
    selectTab.setAttribute("aria-selected", String(chosen));
    selectTab.setAttribute("aria-label", tab.path + (tab.dirty ? ", unsaved changes" : ""));
    selectTab.tabIndex = chosen ? 0 : -1;
    selectTab.title =
      tab.path + (tab.conflict ? " · Changed on disk" : "") + " · Alt-click to open beside";
    const tag = document.createElement("i");
    const ext = tab.label.includes(".") ? tab.label.split(".").pop()!.toUpperCase() : "";
    tag.className = "file-icon" + (["RS", "HTML", "JS", "JSON", "MD"].includes(ext) ? " warm" : "");
    tag.setAttribute("aria-hidden", "true");
    tag.textContent = ext && ext.length <= 4 ? ext : "≡";
    const label = document.createElement("span");
    label.textContent = titleFor(tab);
    selectTab.append(tag, label);
    selectTab.onclick = (event) => {
      tools.narrowSelection();
      if (event.altKey) views.beside();
      documents.activate(tab);
    };
    selectTab.onkeydown = (event) => {
      if (["ArrowLeft", "ArrowRight"].includes(event.key)) {
        event.preventDefault();
        cycle(event.key === "ArrowLeft" ? -1 : 1);
        tabs.querySelector<HTMLButtonElement>(".active .select-tab")?.focus();
      }
    };
    const close = document.createElement("button");
    close.type = "button";
    close.title = "Close " + tab.label;
    close.setAttribute("aria-label", close.title);
    close.className = "remove-tab";
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    const glyph = document.createElementNS(svg.namespaceURI, "use");
    glyph.setAttribute("href", "#i-close");
    svg.setAttribute("aria-hidden", "true");
    svg.append(glyph);
    close.append(svg);
    close.onclick = () => void documents.close(tab);
    wrapper.onauxclick = (e) => {
      if (e.button === 1) void documents.close(tab);
    };
    wrapper.append(selectTab, close);
    fragment.append(wrapper);
    if (chosen) active = wrapper;
  }
  tabs.replaceChildren(fragment);
  tabs.scrollLeft = scroll;
  active?.scrollIntoView({ block: "nearest", inline: "nearest" });
}
tabs.addEventListener(
  "wheel",
  (e) => {
    if (e.deltaY && tabs.scrollWidth > tabs.clientWidth) {
      e.preventDefault();
      tabs.scrollLeft += e.deltaY;
    }
  },
  { passive: false },
);

type Option = [string, () => void];
function banner(text: string, options: Option[] = []) {
  byId("notice").hidden = !text;
  byId("notice-text").textContent = text;
  const parent = byId("notice-options");
  parent.replaceChildren();
  for (const [label, action] of options) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = label;
    button.onclick = action;
    parent.append(button);
  }
}
function renderIssue(tab: Tab) {
  const retry = () => void documents.read(tab);
  const copy = () => void documents.save(tab, true);
  if (documents.resolving) {
    if (tab.saving) return banner("Saving the reviewed result…");
    banner(tab.issue || "Edit your result to combine changes. The disk side is read-only.", [
      ["Save copy", copy],
      ["Reload disk", () => void documents.reload(tab)],
    ]);
  } else if (tab.conflict === "unavailable" && !tab.issue) {
    banner("Checking the saved version of your draft…", [["Save copy", copy]]);
  } else if (tab.conflict === "unavailable") {
    banner("Disk version unavailable. " + tab.issue, [
      ["Retry read", retry],
      ["Save copy", copy],
    ]);
  } else if (tab.conflict) {
    banner(tab.issue || "This file changed on disk. Your edits are still here.", [
      ["Compare", () => documents.compare(tab)],
      ["Save copy", copy],
      ["Reload", () => void documents.reload(tab)],
    ]);
  } else if (tab.issue) {
    banner(
      tab.issue,
      tab.model
        ? [
            ["Save copy", copy],
            [
              "Dismiss",
              () => {
                tab.issue = "";
                banner("");
              },
            ],
          ]
        : [
            ["Retry", retry],
            ["Close", () => void documents.close(tab)],
          ],
    );
  } else banner("");
}
function updateCursor() {
  const editor = documents.textEditor;
  const pos = editor.getPosition();
  const selection = editor.getSelection();
  const count =
    selection && !selection.isEmpty() ? editor.getModel()?.getValueLengthInRange(selection) : 0;
  byId("cursor").textContent = pos
    ? "Ln " + pos.lineNumber + ", Col " + pos.column + (count ? " · " + count + " selected" : "")
    : "";
}
function issues() {
  const model = documents.editor.getModel();
  const markers = model ? ed.getModelMarkers({ resource: model.uri }) : [];
  const count = markers.filter(
    (m) => m.severity === MarkerSeverity.Error || m.severity === MarkerSeverity.Warning,
  ).length;
  button("problems").hidden = !count;
  byId("problem-count").textContent = String(count);
}
function updateStatus() {
  const reading = !documents.comparing && views.expanded() && !!documents.preview;
  const tab = reading ? documents.preview : documents.active;
  const model = tab?.model;
  const opts = model?.getOptions();
  const language = languages.getLanguages().find((l) => l.id === model?.getLanguageId());
  const review = !!documents.reviewPath;
  button("save").disabled = !model || !!tab?.saving || review;
  button("diff-save").hidden = !documents.resolving;
  button("diff-save").disabled = !documents.resolving || !!tab?.saving || !!tab?.reading;
  const saveLabel = documents.resolving ? "Save reviewed result" : "Save file";
  button("save").title = saveLabel + " (Ctrl+S)";
  button("save").setAttribute("aria-label", saveLabel);
  button("codex").disabled = review || reading;
  button("web-link").disabled = !model || review || reading;
  byId("shell").classList.toggle("reviewing", review || reading);
  button("save").dataset.dirty = String(!!tab?.dirty);
  button("collect").hidden = !documents.canCollect || review || reading;
  button("collect").disabled = !!tab?.saving || documents.collecting;
  button("source-pin").hidden = !documents.canCollect || documents.comparing || reading;
  button("source-pin").disabled = documents.pinning || !!tab?.saving || !!tab?.reading;
  button("source-pin").title = tab?.dirty
    ? "Save edits before making a source pin (Ctrl+Alt+P)"
    : "Make source pin (Ctrl+Alt+P) · Keep a shortcut to this position in the live project file";
  byId("origin").hidden = !tab?.file || !("asset" in tab.file);
  views.update();
  byId("status").textContent = tab?.saving
    ? "Saving…"
    : tab?.dirty
      ? "Unsaved changes"
      : tab?.file
        ? tab.path
        : "Untitled";
  byId("status").title = tab?.path ?? "";
  byId("language").textContent = language?.aliases?.[0] ?? model?.getLanguageId() ?? "";
  byId("indent").textContent = opts
    ? (opts.insertSpaces ? "Spaces: " : "Tab size: ") + opts.tabSize
    : "";
  byId("eol").textContent = model ? (model.getEOL() === "\n" ? "LF" : "CRLF") : "";
  if (review) {
    byId("status").textContent = "Read only · " + documents.reviewPath;
    byId("status").title = documents.reviewPath ?? "";
    banner("");
  } else if (reading && tab) {
    byId("status").textContent = (tab.dirty ? "Unsaved · " : "Reading · ") + tab.path;
    banner("");
  } else if (tab) renderIssue(tab);
  updateCursor();
  issues();
}
function changed(what: "tabs" | "status" | "saved") {
  if (typingEnabled) syncTyping();
  if (what === "saved") tools.saved();
  if (what === "tabs") {
    renderTabs();
    sendSession();
  }
  updateStatus();
}

function cycle(by: number) {
  const tab = documents.active;
  if (!tab) return;
  const index = documents.tabs.indexOf(tab);
  const n = documents.tabs.length;
  documents.activate(documents.tabs[(index + by + n) % n]);
}
function restore() {
  const reviewing = !!documents.reviewPath;
  documents.uncompare();
  // The Git overlay defers disk refreshes while it owns the surface.
  if (reviewing) documents.refresh();
  documents.focus();
}

function focusText() {
  if (documents.resolving) documents.focus();
  else restore();
}

function selectedText() {
  if (documents.reviewPath) return "";
  const editor = documents.textEditor;
  const selection = editor.getSelection();
  return selection &&
    !selection.isEmpty() &&
    selection.startLineNumber === selection.endLineNumber &&
    selection.endColumn - selection.startColumn <= 160
    ? (editor.getModel()?.getValueInRange(selection) ?? "")
    : "";
}
async function searchTabs() {
  const selected = selectedText();
  let matches: SearchHit[] = [];
  const hit = await select<SearchHit>({
    title: "Find in loaded tabs",
    hint: "Search text, including unsaved edits",
    value: selected,
    search(query) {
      const result = documents.search(query);
      matches = result.hits;
      const count = result.limited
        ? "First " + matches.length + " matches"
        : matches.length + (matches.length === 1 ? " match" : " matches");
      const coverage = result.loaded + " of " + documents.tabs.length + " tabs loaded";
      const note = query ? count + " · " + coverage : coverage + " · Includes unsaved edits";
      return {
        items: matches.map(({ tab, model, range }, index) => ({
          name: String(index),
          detail: tab.path + ":" + range.startLineNumber + ":" + range.startColumn,
          hit: matchPreview(
            model.getLineContent(range.startLineNumber),
            range.startColumn,
            range.endColumn,
          ),
        })),
        note,
      };
    },
    validate: (index) => matches[Number(index)],
  });
  if (hit) documents.reveal(hit);
  else documents.focus();
}

async function findFile() {
  const file = (name: string, beside = false) => ({
    name,
    beside,
    cursor: quickLocation(byId<HTMLInputElement>("query").value).cursor,
  });
  const answer = await select({
    title: "Find file",
    hint: "File name, path, or file:line:column",
    filter: (text) => quickLocation(text).query,
    source: async () => {
      const { names, limited } = await host.request("index", {});
      const items = names.map((name) => {
        const parts = name.replaceAll("\\", "/").split("/");
        const label = parts.pop();
        return { name, label, detail: parts.join("/") };
      });
      return {
        items,
        note: limited
          ? "Some files are outside the index."
          : items.length
            ? "↑ ↓ to choose · Enter to open · Ctrl Enter beside"
            : "No text files in this work corner.",
      };
    },
    validate: (name) => file(name),
    beside: (name) => file(name, true),
  });
  if (answer) {
    tools.narrowSelection();
    if (answer.beside) views.beside();
    await documents.jump(answer.name, answer.cursor);
  } else documents.focus();
}
async function goToLine() {
  const editor = documents.textEditor;
  const model = editor.getModel();
  if (!model) return;
  const answer = await select({
    title: "Go to line",
    hint: "Line or line:column",
    accept: "Go",
    note: "Lines 1–" + model.getLineCount(),
    validate: lineColumn,
  });
  focusText();
  if (!answer || documents.textEditor !== editor || editor.getModel() !== model) return;
  documents.bookmark();
  const point = model.validatePosition({ lineNumber: answer[0], column: answer[1] });
  editor.setPosition(point);
  editor.revealPositionInCenter(point);
}
async function indent() {
  const tab = documents.active;
  if (!tab?.model) return;
  const choice = await choose(
    "Indent with",
    ["Spaces · 2", "Spaces · 4", "Spaces · 8", "Tabs · 2", "Tabs · 4", "Tabs · 8"].map((name) => ({
      name,
    })),
  );
  if (choice)
    tab.model.updateOptions({
      insertSpaces: choice.startsWith("Spaces"),
      tabSize: Number(choice.slice(-1)),
    });
  documents.focus();
}
async function language() {
  const tab = documents.active;
  if (!tab?.model) return;
  const all = languages.getLanguages();
  const choice = await choose(
    "Choose language",
    all
      .map((l) => ({ name: l.id, label: l.aliases?.[0] ?? l.id }))
      .sort((a, b) => a.name.localeCompare(b.name)),
  );
  if (choice) ed.setModelLanguage(tab.model, choice);
  documents.focus();
}
async function eol() {
  const tab = documents.active;
  if (!tab?.model) return;
  const choice = await choose("Line endings", [{ name: "LF" }, { name: "CRLF" }]);
  if (choice) {
    tab.model.pushStackElement();
    tab.model.pushEOL(choice === "LF" ? ed.EndOfLineSequence.LF : ed.EndOfLineSequence.CRLF);
    tab.model.pushStackElement();
    updateStatus();
  }
  documents.focus();
}
async function codex() {
  if (documents.reviewPath) return message("Open the working file before asking Codex.");
  const file = documents.active?.file;
  const editor = documents.textEditor;
  const selected =
    editor
      .getSelections()
      ?.filter((r) => !r.isEmpty())
      .map((r) => editor.getModel()?.getValueInRange(r))
      .join("\n") ?? "";
  try {
    await host.request("codex", {
      ...(file ? locator(file) : {}),
      ...(selected ? { selection: selected } : {}),
    });
  } catch (error) {
    message(textOf(error), 5000);
  }
}

function action(id: string) {
  if (documents.comparing && id === "actions.find") return documents.findChanges();
  focusText();
  const operation = documents.textEditor.getAction(id);
  if (!operation?.isSupported()) return message("This action isn’t available for the current file.");
  void operation.run().catch((error) => message(textOf(error)));
}
function font(by: number) {
  size = by === 0 ? 14 : fontSize(size + by);
  syncPreferences();
}
function changeTheme(next: Theme) {
  theme = next;
  syncPreferences();
}

function openBrowser() {
  return host.request("browser", {}).catch((e) => message(textOf(e)));
}
function returnToWorld() {
  return host.request("exit", {}).catch((e) => message(textOf(e)));
}
type Action = { id?: string; name: string; shortcut?: string; run: () => unknown; review?: boolean };
const actions: Action[] = [
  { id: "find-file", name: "Find file", review: true, shortcut: "Ctrl P", run: findFile },
  {
    id: "new-file",
    name: "New file",
    review: true,
    shortcut: "Ctrl N",
    run: () => documents.newFile(),
  },
  {
    id: "save",
    name: "Save file",
    shortcut: "Ctrl S",
    run: async () => {
      if (documents.resolving) return documents.saveResult();
      const reader = views.expanded() && documents.preview;
      if (!reader) return documents.save();
      if (!(await documents.save(reader)) && documents.preview === reader) views.editReader();
    },
  },
  { name: "Save a copy", shortcut: "Ctrl Shift S", run: () => documents.save(documents.active, true) },
  { name: "Save all files", shortcut: "Ctrl Alt S", run: () => documents.saveAll() },
  {
    id: "switch-tab",
    name: "Search open tabs",
    review: true,
    shortcut: "Ctrl E",
    run: () => views.tabs(),
  },
  { id: "split", name: "Toggle split editor", shortcut: "Ctrl \\", run: views.split },
  { id: "markdown", name: "Toggle Markdown preview", shortcut: "Ctrl Shift V", run: views.markdown },
  { name: "Focus other pane", shortcut: "F6", run: views.focus },
  { name: "Expand or restore Markdown reader", shortcut: "Alt Shift M", run: views.toggleReading },
  { name: "Swap editor panes", run: () => documents.swap() },
  { name: "Close saved tabs", shortcut: "Ctrl Shift W", run: () => documents.closeSaved() },
  { name: "Close other saved tabs", run: () => documents.closeSaved(true) },
  { name: "Close active tab", shortcut: "Ctrl W", run: () => documents.close() },
  { name: "Reopen closed tab", review: true, shortcut: "Ctrl Shift T", run: () => documents.reopen() },
  {
    name: "Reload from disk",
    run: () => {
      const t = documents.active;
      if (t?.file && !t.fresh) return documents.reload(t);
      message("Save this file first.");
    },
  },
  { name: "Find in file", review: true, shortcut: "Ctrl F", run: () => action("actions.find") },
  {
    name: "Find in project",
    review: true,
    shortcut: "Ctrl Shift F",
    run: () => tools.show("search", selectedText()),
  },
  { name: "Find in loaded tabs", review: true, shortcut: "Ctrl Alt F", run: searchTabs },
  { name: "Git changes", review: true, shortcut: "Ctrl Shift G", run: () => tools.show("git") },
  {
    name: "Go to symbol in file",
    shortcut: "Ctrl Shift O",
    run: () => action("editor.action.quickOutline"),
  },
  { name: "Go to definition", shortcut: "F12", run: () => action("editor.action.revealDefinition") },
  { name: "Rename symbol", shortcut: "F2", run: () => action("editor.action.rename") },
  { name: "Toggle line comment", shortcut: "Ctrl /", run: () => action("editor.action.commentLine") },
  {
    name: "Format document",
    shortcut: "Alt Shift F",
    run: () => action("editor.action.formatDocument"),
  },
  { name: "Select all occurrences", run: () => action("editor.action.selectHighlights") },
  {
    name: "Replace in file",
    shortcut: "Ctrl H",
    run: () => action("editor.action.startFindReplaceAction"),
  },
  { id: "cursor", name: "Go to line", shortcut: "Ctrl G", run: goToLine },
  { name: "Go back", review: true, shortcut: "Alt ←", run: () => documents.navigate(false) },
  { name: "Go forward", review: true, shortcut: "Alt →", run: () => documents.navigate(true) },
  {
    name: "Undo",
    shortcut: "Ctrl Z",
    run: () => {
      focusText();
      documents.textEditor.trigger("keyboard", "undo", null);
    },
  },
  {
    name: "Redo",
    shortcut: "Ctrl Y",
    run: () => {
      focusText();
      documents.textEditor.trigger("keyboard", "redo", null);
    },
  },
  { id: "collect", name: "Copy to pockets", run: () => documents.collect() },
  {
    id: "source-pin",
    name: "Make source pin",
    shortcut: "Ctrl Alt P",
    run: () => documents.makeSourcePin(),
  },
  { id: "codex", name: "Ask Codex", run: codex },
  {
    id: "web-link",
    name: "Review web link",
    shortcut: "Ctrl Alt L",
    run: () => reviewLink(editorAddress(documents.textEditor) ?? "", "Editor"),
  },
  { id: "browser", name: "Open browser", review: true, shortcut: "Ctrl Shift L", run: openBrowser },
  { name: "Toggle terminal", review: true, shortcut: "Ctrl `", run: panel.toggle },
  {
    name: "Toggle word wrap",
    shortcut: "Alt Z",
    run: () => {
      wrap.checked = !wrap.checked;
      syncPreferences();
    },
  },
  {
    name: "Toggle light or dark theme",
    review: true,
    run: () => changeTheme(theme === "dark" ? "light" : "dark"),
  },
  { id: "language", name: "Change language", run: language },
  { id: "indent", name: "Change indentation", run: indent },
  { id: "eol", name: "Choose line endings", run: eol },
  {
    id: "preferences",
    name: "Editor settings",
    review: true,
    shortcut: "Ctrl ,",
    run: () => settings.showModal(),
  },
  {
    name: "Quick find across the island",
    review: true,
    shortcut: "Ctrl Alt K",
    run: () => host.request("quick_find", {}).catch((error) => message(textOf(error))),
  },
  { name: "Return to world", review: true, shortcut: "Ctrl Shift Q", run: returnToWorld },
];
async function commands() {
  const visible = actions.filter((action) => {
    if (documents.reviewPath) return action.review;
    if (action.id === "web-link") return !button("web-link").disabled;
    if (action.id === "collect") return documents.canCollect;
    if (action.id === "source-pin") return !button("source-pin").hidden;
    if (action.run === views.toggleReading) return !!documents.preview;
    if (action.id === "markdown") return !button("markdown").hidden;
    return true;
  });
  if (documents.reviewPath) {
    if (!byId("diff-open").hidden)
      visible.unshift({
        name: "Open working file",
        review: true,
        run: () => button("diff-open").click(),
      });
  } else if (documents.resolving) {
    const index = visible.findIndex((entry) => entry.id === "save");
    if (index !== -1) visible[index] = { ...visible[index], name: "Save reviewed result" };
  }
  if (documents.comparing)
    visible.push({ name: "Close comparison", shortcut: "Esc", review: true, run: restore });
  const name = await choose("Commands", visible);
  const command = visible.find((entry) => entry.name === name);
  if (command) perform(command);
  else documents.focus();
}

function perform(command: Action) {
  if (command.id === "web-link" && button("web-link").disabled) return;
  if (command.id === "source-pin" && button("source-pin").hidden)
    return message("Open a saved project file to make a source pin.");
  // Editing shortcuts must never act on the buffer behind a Git preview.
  if (documents.reviewPath && !command.review) return message("Open the working file to edit it.");
  if (
    views.expanded() &&
    !command.review &&
    command.id !== "save" &&
    command.id !== "markdown" &&
    command.run !== views.toggleReading &&
    command.run !== views.focus
  )
    views.editReader();
  void command.run();
}
for (const command of actions) {
  if (command.id) button(command.id).onclick = () => perform(command);
}
button("commands").onclick = () => void commands();
button("project-search").onclick = () => tools.toggle("search", selectedText());
button("git-changes").onclick = () => tools.toggle("git");
button("loaded-tabs").onclick = () => void searchTabs();
button("diff-save").onclick = () => void documents.saveResult();
button("diff-prev").onclick = () => documents.navigateChange(false);
button("diff-next").onclick = () => documents.navigateChange(true);
button("diff-open").onclick = () => {
  const path = documents.reviewPath;
  if (!path) return;
  documents.uncompare();
  documents.open({ relative: path });
};
button("reset-size").onclick = () => font(0);
button("back-edit").onclick = restore;
button("light").onclick = () => changeTheme("light");
button("dark").onclick = () => changeTheme("dark");
button("smaller").onclick = () => font(-1);
button("larger").onclick = () => font(1);
button("pref-close").onclick = () => settings.close();
button("problems").onclick = () => action("editor.action.marker.nextInFiles");
settings.onclose = () => documents.focus();
wrap.onchange = syncPreferences;
protection.onchange = async () => {
  const enabled = protection.checked;
  protection.disabled = true;
  try {
    await host.request("protection", { enabled });
    setRecovery(enabled);
    if (!enabled)
      byId("recovery-state").textContent = "Existing drafts stay until you save or discard.";
  } catch (error) {
    protection.checked = !enabled;
    message(textOf(error));
  } finally {
    protection.disabled = false;
  }
};
ed.onDidChangeMarkers(() => {
  clearTimeout(statusTimer);
  statusTimer = window.setTimeout(issues, 60);
});

function shortcut(e: KeyboardEvent) {
  if (e.isComposing || e.defaultPrevented) return;
  const ctrl = e.ctrlKey || e.metaKey;
  const key = e.key.toLowerCase();
  const run = (fn: () => unknown) => {
    e.preventDefault();
    e.stopImmediatePropagation();
    if (!e.repeat) void fn();
  };
  if (key === "f5") e.preventDefault();
  if (ready && !document.querySelector("dialog[open]")) {
    if (ctrl && e.altKey && !e.shiftKey && key === "k" && !e.getModifierState("AltGraph"))
      return run(() => host.request("quick_find", {}).catch((error) => message(textOf(error))));
    const digit = ctrl && !e.altKey ? shortcutNumber(e.code, key) : 0;
    if (digit && e.shiftKey && digit <= 6)
      return run(() => {
        sendSession();
        void host.request("go_corner", { index: digit - 1 }).catch((error) => message(textOf(error)));
      });
    if (digit && !e.shiftKey)
      return run(() => {
        const tab = documents.tabs[digit === 9 ? documents.tabs.length - 1 : digit - 1];
        if (tab) {
          tools.narrowSelection();
          documents.activate(tab);
        }
      });
    if (ctrl && e.code === "Backquote") return run(panel.toggle);
    if (ctrl && e.shiftKey && !e.altKey && key === "q") return run(returnToWorld);
    if (ctrl && e.shiftKey && !e.altKey && key === "l") return run(openBrowser);
    if (ctrl && e.shiftKey && !e.altKey && key === "j")
      return run(() => host.request("chat_dock", {}).catch((error) => message(textOf(error))));
    if (panel.focused()) {
      if (ctrl && e.shiftKey && !e.altKey && key === "f") return run(panel.showFind);
      if (ctrl && (key === "=" || key === "+")) return run(() => font(1));
      if (ctrl && key === "-") return run(() => font(-1));
      return;
    }
  }
  if (ctrl && ["r", "w", "s", "o", "p", "n"].includes(key)) e.preventDefault();
  if (!ready || document.querySelector("dialog[open]")) return;
  if (
    key === "escape" &&
    documents.comparing &&
    !tools.focused() &&
    !document.querySelector(".find-widget.visible")
  )
    return run(restore);
  if (
    key === "escape" &&
    tools.visible() &&
    !tools.focused() &&
    matchMedia("(max-width:694px)").matches
  )
    return run(() => tools.close());
  if (!ctrl && e.altKey && !e.shiftKey && (key === "arrowleft" || key === "arrowright")) {
    return run(() => {
      tools.narrowSelection();
      documents.navigate(key === "arrowright");
    });
  }
  if (key === "f4" && !ctrl && !e.altKey && tools.mode() === "search")
    return run(() => tools.nextHit(e.shiftKey ? -1 : 1));
  if (documents.comparing) {
    if (key === "f7" && !ctrl && !e.altKey) return run(() => documents.navigateChange(!e.shiftKey));
    if (ctrl && key === "w") return run(restore);
  }
  if (views.expanded() && key === "escape") return run(views.toggleReading);
  if (views.expanded() && ctrl && !e.shiftKey && !e.altKey && key === "w")
    return run(() => documents.join());
  if (
    ctrl &&
    key === "f" &&
    !e.shiftKey &&
    !e.altKey &&
    (views.expanded() || byId("reader").contains(document.activeElement))
  )
    return run(views.findPreview);
  if (ctrl && e.shiftKey && key === "v" && button("markdown").hidden) return;
  if (documents.preview && byId("reader").contains(document.activeElement)) {
    if (ctrl && !e.shiftKey && !e.altKey && key === "w") return run(() => documents.join());
    if (key === "escape") return run(() => documents.focus());
  }
  if (ctrl && !e.altKey && !e.shiftKey && e.code === "Backslash") return run(views.split);
  if (ctrl && key === "tab")
    return run(() => {
      tools.narrowSelection();
      cycle(e.shiftKey ? -1 : 1);
    });
  if (ctrl && (key === "=" || key === "+")) return run(() => font(1));
  if (ctrl && key === "-") return run(() => font(-1));
  if (ctrl && key === "0") return run(() => font(0));
  if ((ctrl && e.shiftKey && key === "p") || key === "f1") return run(commands);
  if (ctrl && !e.shiftKey && key === "o") return run(findFile);
  const combo =
    (ctrl ? "Ctrl " : "") +
    (e.altKey ? "Alt " : "") +
    (e.shiftKey ? "Shift " : "") +
    e.key.toUpperCase();
  const match = actions.find((command) => command.shortcut === combo);
  if (match && !["Ctrl Z", "Ctrl Y"].includes(combo)) run(() => perform(match));
}
window.addEventListener("keydown", shortcut, true);
window.addEventListener("focus", () => {
  if (ready) documents.refresh();
});
window.addEventListener("blur", () => sendSession());
window.addEventListener(
  "wheel",
  (event) => {
    if (!ready || !event.ctrlKey || !event.deltaY) return;
    event.preventDefault();
    font(event.deltaY < 0 ? 1 : -1);
  },
  { passive: false },
);

async function start() {
  banner("");
  document.querySelector<HTMLElement>(".tools")!.inert = true;
  try {
    const workspace = await host.request("ready", {});
    size = fontSize(workspace.fontSize);
    wrap.checked = workspace.wrap ?? false;
    theme = workspace.theme === "dark" ? "dark" : "light";
    document.title = workspace.name + " · Work corner";
    const path = workspace.project.replaceAll("/", "\\");
    byId("term-path").textContent = path;
    byId("term-path").title = path;
    syncPreferences();
    documents.restore(workspace);
    views.restore(workspace);
    ready = true;
    syncTyping();
    document.querySelector<HTMLElement>(".tools")!.inert = false;
    for (const file of pendingOpen.splice(0)) openIncoming(file);
    // A forced dirty session acknowledges the approved recovery even if no
    // document was loaded lazily and no content-change event has fired.
    sendSession(true, pendingQuery);
    pendingQuery = undefined;
    setRecovery(!!workspace.recovery);
    const recovered = workspace.drafts?.length ?? 0;
    if (recovered)
      message(
        recovered === 1 ? "Restored one unsaved draft." : "Restored " + recovered + " unsaved drafts.",
        4200,
      );
  } catch (error) {
    byId("status").textContent = "Work corner unavailable";
    banner(textOf(error), [["Retry", () => void start()]]);
  }
}
void start();
