import type { editor as ed } from "monaco-editor";
import type { Documents, Tab } from "./documents.ts";
import { describeLanguage } from "./core.ts";
import { makeEditor } from "./editor.ts";
import { button, byId, message, select } from "./picker.ts";
import { reading } from "./reading.ts";
import type { Review } from "./links.ts";
import type { Workspace } from "./protocol.ts";

export function panes(
  documents: Documents,
  changed: () => void,
  cursor: () => void,
  showCode: () => void,
  modeChanged: () => void,
  review: Review,
) {
  const box = byId("panes");
  const divider = byId("divider");
  const primary = documents.left.editor;
  let other: ed.IStandaloneCodeEditor | undefined;
  let timer = 0;
  let ratio = 50;
  let stacked = false;
  let size = 14;
  let wrap = false;

  function persist() {
    clearTimeout(timer);
    timer = window.setTimeout(changed, 620);
  }
  const preview = reading(documents, persist, modeChanged, review);

  function watch(editor: ed.IStandaloneCodeEditor, side: 0 | 1) {
    editor.onDidFocusEditorWidget(() => {
      if (!documents.comparing) documents.focusPane(side, false);
    });
    editor.onDidChangeCursorSelection(() => {
      if (documents.editor === editor) cursor();
      persist();
    });
    editor.onDidScrollChange((e) => {
      if (e.scrollTopChanged && documents.sideBySide) persist();
    });
  }
  watch(primary, 0);

  function second() {
    if (!other) {
      other = makeEditor("other-editor", "Second editor");
      other.updateOptions({ fontSize: size, wordWrap: wrap ? "on" : "off" });
      watch(other, 1);
    }
    return other;
  }
  function preferences(next: number, wrapping: boolean) {
    size = next;
    wrap = wrapping;
    other?.updateOptions({ fontSize: size, wordWrap: wrap ? "on" : "off" });
    box.style.setProperty("--reading-size", Math.max(13, Math.min(30, size + 1)) + "px");
    preview.reflow();
  }
  function layout() {
    if (!box.clientWidth || !box.clientHeight) return;
    stacked = box.clientWidth < 660;
    box.classList.toggle("stacked", stacked);
    divider.setAttribute("aria-orientation", stacked ? "horizontal" : "vertical");
    const total = (stacked ? box.clientHeight : box.clientWidth) - 7;
    const minimum = Math.min(
      50,
      Math.max(20, Math.ceil(((stacked ? 112 : 282) * 100) / Math.max(1, total))),
    );
    const actual = Math.min(100 - minimum, Math.max(minimum, ratio));
    box.style.setProperty("--first", Math.round((total * actual) / 100) + "px");
    divider.setAttribute("aria-valuemin", String(minimum));
    divider.setAttribute("aria-valuemax", String(100 - minimum));
    divider.setAttribute("aria-valuenow", String(Math.round(actual)));
    primary.layout();
    if (documents.right) other?.layout();
    preview.reflow();
  }
  new ResizeObserver(layout).observe(box);

  function balance(value: number) {
    ratio = Math.min(80, Math.max(20, Math.round(value)));
    layout();
    persist();
  }
  divider.addEventListener("pointerdown", (event) => {
    if (event.button !== 0) return;
    divider.setPointerCapture(event.pointerId);
    divider.focus();
  });
  let frame = 0;
  divider.addEventListener("pointermove", (event) => {
    if (!divider.hasPointerCapture(event.pointerId)) return;
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => {
      const bounds = box.getBoundingClientRect();
      const axis = stacked ? event.clientY - bounds.top : event.clientX - bounds.left;
      const total = stacked ? bounds.height : bounds.width;
      if (total > 7) balance((100 * (axis - 3.5)) / (total - 7));
    });
  });
  divider.addEventListener("dblclick", () => balance(50));
  divider.addEventListener("keydown", (event) => {
    const step = event.shiftKey ? 10 : 3;
    const previous = Number(divider.getAttribute("aria-valuenow"));
    if (event.key === "Enter") balance(50);
    else if (["ArrowLeft", "ArrowUp"].includes(event.key)) balance(previous - step);
    else if (["ArrowRight", "ArrowDown"].includes(event.key)) balance(previous + step);
    else return;
    event.preventDefault();
  });

  function fileCaption(side: "left" | "right", tab: Tab | null) {
    const label = button(side + "-file");
    const title = tab?.label ?? "";
    label.querySelector("span")!.textContent = (tab?.dirty ? "●  " : "") + title;
    label.title = (tab?.path ?? "Choose a tab") + " · Search open tabs";
    label.classList.toggle("warning", !!tab?.conflict || !!tab?.issue);
    const status = byId(side === "left" ? "file-status" : "other-status");
    status.hidden = !!tab?.model || !tab;
    status.textContent = tab?.reading ? "Opening file…" : tab?.issue ? "File unavailable" : "";
  }

  function canPreview(tab: Tab | null) {
    return !!tab && (tab.model?.getLanguageId() ?? describeLanguage(tab.label)) === "markdown";
  }

  function update() {
    const mode = documents.preview ? "markdown" : documents.right ? "split" : "single";
    const changedMode = mode !== box.dataset.mode;
    box.dataset.mode = mode;
    box.dataset.active = documents.editor === primary ? "left" : "right";
    box.inert = documents.comparing;
    const split = button("split");
    split.setAttribute("aria-pressed", String(!!documents.right));
    split.disabled = documents.comparing;
    split.title = (documents.right ? "Keep focused editor" : "Split editor") + " (Ctrl+\\)";
    const md = button("markdown");
    md.hidden = !canPreview(documents.active) && !documents.preview;
    md.disabled = documents.comparing;
    md.setAttribute("aria-pressed", String(!!documents.preview));
    md.title =
      (documents.preview && (!canPreview(documents.active) || documents.preview === documents.active)
        ? "Close preview"
        : "Preview Markdown") + " (Ctrl+Shift+V)";
    fileCaption("left", documents.left.tab);
    fileCaption("right", documents.right?.tab ?? null);
    const heading = byId("reading-title");
    heading.querySelector("span")!.textContent = documents.preview?.label ?? "";
    heading.title = documents.preview?.path ?? "";
    preview.update();
    if (changedMode) layout();
  }

  async function tabs(side?: 0 | 1) {
    const list = [...documents.tabs];
    const rows = new Map(
      list.map((tab, i) => [
        tab.file && "asset" in tab.file ? tab.label + " · Island " + (i + 1) : tab.path,
        tab,
      ]),
    );
    const choice = await select<{ tab: Tab; close: boolean; other?: boolean }>({
      title: "Open tabs",
      hint: "Search by file name or path",
      source: async () => ({
        note: "Enter to open · Ctrl Enter beside · Ctrl W close",
        items: [...rows].map(([name, tab]) => {
          const location =
            tab.file && "asset" in tab.file
              ? "Island copy"
              : tab.path.split("/").slice(0, -1).join("/");
          const state = tab.conflict
            ? "Changed on disk"
            : tab.dirty
              ? "Unsaved"
              : tab.issue
                ? "Unavailable"
                : "";
          const which =
            tab === documents.active
              ? "Current"
              : tab === documents.preview
                ? "Preview"
                : tab === documents.right?.tab || tab === documents.left.tab
                  ? "Visible"
                  : "";
          return {
            name,
            label: tab.label,
            detail: [state, location].filter(Boolean).join(" · "),
            shortcut: which,
          };
        }),
      }),
      validate: (name) => ({ tab: rows.get(name)!, close: false }),
      closeRow: (name) => ({ tab: rows.get(name)!, close: true }),
      beside: (name) => ({ tab: rows.get(name)!, close: false, other: true }),
    });
    if (!choice || !documents.tabs.includes(choice.tab)) return documents.focus();
    if (choice.close) {
      await documents.close(choice.tab);
      documents.focus();
      return;
    }
    showCode();
    if (side !== undefined) documents.focusPane(side, false);
    if (choice.other) beside();
    documents.activate(choice.tab);
  }

  function beside() {
    showCode();
    documents.uncompare();
    if (documents.right) documents.focusPane(documents.editor === primary ? 1 : 0, false);
    else documents.split(second());
  }
  function split() {
    if (documents.comparing) return message("Close the comparison before splitting.");
    if (documents.right) return documents.join();
    showCode();
    documents.split(second());
  }
  function markdown() {
    if (documents.preview && (!canPreview(documents.active) || documents.active === documents.preview))
      return documents.join();
    if (!documents.active || !canPreview(documents.active))
      return message("Choose a Markdown tab to preview.");
    showCode();
    documents.markdown(documents.active);
  }
  function focus() {
    if (preview.expanded()) preview.zoom(false);
    if (documents.right) return documents.focusPane(documents.editor === primary ? 1 : 0);
    if (documents.preview && !byId("reader").contains(document.activeElement))
      return byId("reader").focus({ preventScroll: true });
    documents.focus();
  }
  function restore(workspace: Workspace) {
    const state = documents.restoredLayout(workspace);
    if (!state) return;
    const tab = documents.tabs[state.right];
    if (!tab || !documents.tabs[state.left]) return;
    ratio = state.ratio;
    if (state.mode === "split") documents.split(second(), tab, state);
    if (state.mode === "markdown") {
      preview.restore(state.follow, state.bTop);
      documents.markdown(tab);
    }
  }
  button("left-file").onclick = () => void tabs(0);
  button("right-file").onclick = () => void tabs(1);
  button("swap").onclick = () => documents.swap();
  button("left-close").onclick = () => documents.join(true);
  button("right-close").onclick = () => documents.join(false);
  return {
    split,
    beside,
    markdown,
    tabs,
    focus,
    update,
    layout,
    preferences,
    restore,
    toggleReading: preview.toggle,
    expanded: preview.expanded,
    findPreview: preview.find,
    editReader: preview.edit,
    snapshot: () => documents.layout(ratio, preview.follow(), preview.top()),
  };
}
