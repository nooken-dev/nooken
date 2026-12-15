import { editor as ed, type IRange, Uri } from "monaco-editor";
import {
  describeLanguage,
  keyOf,
  locator,
  nameOf,
  pathOf,
  relativePath,
  Revision,
  saveHint,
} from "./core.ts";
import { byId, confirmChoice, message, select, textOf } from "./picker.ts";
import type {
  Comparison,
  Cursor,
  DiskFile,
  Draft,
  FileRef,
  Host,
  Layout,
  Workspace,
} from "./protocol.ts";
import { checkedDrafts, DraftError } from "./drafts.ts";

export class Tab {
  file: FileRef | null;
  model: ed.ITextModel | null = null;
  revision = new Revision("", 0);
  view: ed.ICodeEditorViewState | null = null;
  otherView: ed.ICodeEditorViewState | null = null;
  conflict: DiskFile | "unavailable" | null = null;
  issue = "";
  reading = false;
  loading?: Promise<void>;
  cursor?: Cursor;
  saving: Promise<boolean> | null = null;
  ticket = 0;
  announcedDirty = false;
  constructor(file: FileRef | null) {
    this.file = file;
    this.cursor = file?.cursor;
  }
  get label() {
    return this.file ? nameOf(this.file) : "Untitled";
  }
  get path() {
    return this.file ? pathOf(this.file) : "Untitled";
  }
  get key() {
    return this.file ? keyOf(this.file) : "scratch";
  }
  get fresh() {
    return this.revision.fresh;
  }
  get dirty() {
    // Undo can return to our old save point while a different version is on
    // disk. Keep that conflict protected until explicitly resolved or discarded.
    return (
      !!this.model && (!!this.conflict || this.revision.dirty(this.model.getAlternativeVersionId()))
    );
  }
}

function uri(file: FileRef | null) {
  if (!file) return Uri.from({ scheme: "inmemory", path: "/Untitled" });
  const path =
    "relative" in file
      ? "/project/" + pathOf(file)
      : "/objects/" + encodeURIComponent(file.asset) + "/" + file.name;
  return Uri.from({ scheme: "file", path });
}
function contents(model: ed.ITextModel) {
  return model.getValue(ed.EndOfLinePreference.TextDefined, true);
}

export type SearchHit = {
  tab: Tab;
  model: ed.ITextModel;
  version: number;
  range: IRange;
};
type Change = "tabs" | "status" | "saved";
type Visit = { tab: Tab; point: { lineNumber: number; column: number } };

type Resolution = {
  tab: Tab;
  file: FileRef;
  model: ed.ITextModel;
  hash: string;
};

type Spot = Cursor & { top: number };
type Slot = {
  editor: ed.IStandaloneCodeEditor;
  tab: Tab | null;
  resume?: Spot;
  viewKey: "view" | "otherView";
};

export class Documents {
  tabs: Tab[] = [];
  readonly left: Slot;
  right?: Slot;
  preview: Tab | null = null;
  private side: 0 | 1 = 0;
  private get current() {
    return this.side === 1 && this.right ? this.right : this.left;
  }
  get editor() {
    return this.current.editor;
  }
  get active() {
    return this.current.tab;
  }
  get sideBySide() {
    return !!this.right || !!this.preview;
  }
  private slots() {
    return this.right ? [this.left, this.right] : [this.left];
  }
  collecting = false;
  pinning = false;
  get canCollect() {
    const tab = this.active;
    return !this.reviewPath && !!tab?.model && !!tab.file && "relative" in tab.file && !tab.fresh;
  }
  private readonly host: Host;
  private readonly changed: (change: Change) => void;
  private readonly cursorChanged?: () => void;
  private readonly reserved = new Set<string>();
  // A newer navigation supersedes a pending location, even if the user
  // returns to the same tab before its disk read completes.
  private navigation = 0;
  private previous: Visit[] = [];
  private next: Visit[] = [];
  private readonly closed: { file: FileRef; view: ed.ICodeEditorViewState | null }[] = [];
  private confirmingResult = false;
  private namingSaves = 0;
  private diff?: {
    editor: ed.IStandaloneDiffEditor;
    original: ed.ITextModel;
    snapshot?: ed.ITextModel;
    resolution?: Resolution;
    path?: string;
  };
  get comparing() {
    return !!this.diff;
  }
  get resolving() {
    return !!this.diff?.resolution;
  }
  // Text operations should use the visible result's selection. Pane layout
  // and tab management still belong to the original editor underneath.
  get textEditor() {
    return this.diff?.resolution ? this.diff.editor.getModifiedEditor() : this.editor;
  }
  get reviewPath() {
    return this.diff?.path;
  }

  constructor(
    editor: ed.IStandaloneCodeEditor,
    host: Host,
    changed: (what: Change) => void,
    cursorChanged?: () => void,
  ) {
    this.left = { editor, tab: null, viewKey: "view" };
    this.host = host;
    this.changed = changed;
    this.cursorChanged = cursorChanged;
    ed.registerEditorOpener({
      openCodeEditor: (source, resource, selection) => {
        if (source === this.left.editor || source === this.right?.editor)
          this.focusPane(source === this.left.editor ? 0 : 1, false);
        const editor = this.editor;
        const target = this.tabs.find((tab) => tab.model?.uri.toString() === resource.toString());
        if (target) {
          if (target === this.active) this.bookmark();
          this.activate(target);
          if (selection) {
            if ("startLineNumber" in selection) {
              editor.setSelection(selection);
              editor.revealRangeInCenterIfOutsideViewport(selection);
            } else {
              editor.setPosition(selection);
              editor.revealPositionInCenterIfOutsideViewport(selection);
            }
          }
        }
        // No fallback to an uncontrolled external link.
        return true;
      },
    });
  }

  private *unsaved(): Generator<Draft> {
    if (this.confirmingResult || this.namingSaves || this.tabs.some((tab) => tab.saving))
      throw new DraftError("A save is pending. Let it finish before keeping drafts.");
    this.remember();
    for (const tab of this.tabs) {
      if (!tab.model) {
        if (tab.announcedDirty || tab.fresh || tab.conflict)
          throw new DraftError("An edited tab is unavailable.");
        continue;
      }
      if (!tab.dirty) continue;
      if (tab.reading)
        throw new DraftError("A draft is still checking the file on disk. Try again shortly.");
      yield {
        file: tab.file,
        text: contents(tab.model),
        hash: tab.revision.hash,
        fresh: !tab.file || tab.fresh,
        cursor: tab.cursor ?? { line: 1, column: 1 },
        active: tab === this.active,
      };
    }
  }

  // Use model identities as well as versions. Closing and reopening the
  // same path creates a new model with version numbers starting at one.
  recoveryVersion(): string | undefined {
    if (this.confirmingResult || this.namingSaves) return;
    const edited = [];
    for (const tab of this.tabs) {
      if (tab.saving || (tab.dirty && tab.reading)) return;
      if (tab.dirty && tab.model)
        edited.push([tab.model.id, tab.model.getVersionId(), tab.key, tab.revision.hash, tab.fresh]);
    }
    return edited.length ? JSON.stringify(edited) : "";
  }

  recoveryItems() {
    return checkedDrafts(this.unsaved());
  }

  // Called only for the host's explicit "Keep drafts and quit" query.
  replyDrafts(query: number, ready: boolean) {
    let items: Draft[];
    try {
      if (!ready) throw new DraftError("The work corner is still opening.");
      items = this.recoveryItems();
    } catch (error) {
      return this.host.request("drafts", {
        query,
        items: [],
        error:
          error instanceof DraftError
            ? error.message
            : "A draft could not be read. Your tabs are still open.",
      });
    }
    return this.host.request("drafts", { query, items });
  }

  restore(workspace: Workspace) {
    if (this.tabs.length) throw new DraftError("This work corner is already open.");
    if (workspace.drafts != null && !Array.isArray(workspace.drafts))
      throw new DraftError("The saved drafts are incomplete.");
    const drafts = checkedDrafts(workspace.drafts ?? []);
    const staged = new Map<string, Tab>();
    for (const file of workspace.files) {
      const key = keyOf(file);
      if (!staged.has(key)) staged.set(key, new Tab(file));
    }
    const verify: Tab[] = [];
    let selected: Tab | undefined;
    try {
      for (const draft of drafts) {
        const key = draft.file ? keyOf(draft.file) : "scratch";
        const tab = staged.get(key) ?? new Tab(draft.file);
        staged.set(key, tab);
        tab.file = draft.file;
        tab.cursor = draft.cursor;
        this.install(tab, draft.text, draft.hash, draft.fresh, true);
        if (contents(tab.model!) !== draft.text)
          throw new DraftError("The editor could not restore the exact draft text.");
        if (!draft.fresh) {
          // A restored buffer has no in-memory clean save point. Until the
          // original hash is checked, offer no ordinary write to this path.
          tab.conflict = "unavailable";
          if (draft.active) verify.unshift(tab);
          else verify.push(tab);
        }
        if (draft.active) selected = tab;
      }
      this.tabs.push(...staged.values());
      if (!this.tabs.length) this.scratch();
      else {
        const layout = this.restoredLayout(workspace);
        if (layout) this.left.resume = { line: layout.aLine, column: layout.aColumn, top: layout.aTop };
        this.activate(
          layout ? this.tabs[layout.left] : (selected ?? this.tabs[workspace.current] ?? this.tabs[0]),
        );
      }
    } catch (error) {
      // A retry must not inherit half-installed models, duplicate URIs or
      // an outstanding read from the failed attempt.
      this.left.editor.setModel(null);
      this.left.tab = null;
      this.left.resume = undefined;
      for (const tab of new Set([...staged.values(), ...this.tabs])) {
        tab.ticket++;
        tab.model?.dispose();
      }
      this.tabs.length = 0;
      throw error instanceof DraftError
        ? error
        : new DraftError("The editor could not restore every draft.");
    }
    void this.verifyDrafts(verify);
  }

  // Background drafts appended after the session's file list do not change
  // split indexes. Prefer the explicit active draft if that layout is stale.
  restoredLayout(workspace: Workspace): Layout | undefined {
    const layout = workspace.layout;
    if (
      !layout ||
      !workspace.files[layout.left] ||
      !workspace.files[layout.right] ||
      workspace.files.some((file, index) => this.tabs[index]?.key !== keyOf(file))
    )
      return;
    const selected = workspace.drafts?.find((item) => item.active);
    if (!selected) return layout;
    if (!selected.file) return;
    const key = keyOf(selected.file);
    const left = key === this.tabs[layout.left].key;
    const right = layout.mode === "split" && key === this.tabs[layout.right].key;
    if (!left && !right) return;
    const { line, column } = selected.cursor;
    return right && (!left || layout.focus === 1)
      ? { ...layout, focus: 1, bLine: line, bColumn: column }
      : { ...layout, focus: 0, aLine: line, aColumn: column };
  }

  private async verifyDrafts(tabs: Tab[]) {
    // Read the foreground version first and bound simultaneous host reads.
    // A manual refresh, save or close supersedes the queued check.
    for (const tab of tabs) {
      if (!tab.ticket && this.tabs.includes(tab)) await this.read(tab);
    }
  }

  private scratch() {
    const tab = new Tab(null);
    this.tabs.push(tab);
    this.install(tab, "", "");
    this.activate(tab);
  }
  private find(file: FileRef) {
    const key = keyOf(file);
    return this.tabs.find((tab) => tab.key === key);
  }
  private install(tab: Tab, text: string, hash: string, fresh = false, recovered = false) {
    const attached = this.slots().filter((slot) => slot.tab === tab);
    if (tab.model) {
      if (this.active === tab && !this.reviewPath) this.uncompare();
      for (const slot of attached) {
        tab[slot.viewKey] = slot.editor.saveViewState();
        slot.editor.setModel(null);
      }
      tab.model.dispose();
    }
    const model = ed.createModel(text, describeLanguage(tab.label), uri(tab.file));
    tab.model = model;
    tab.revision = new Revision(hash, recovered ? -1 : model.getAlternativeVersionId(), fresh);
    tab.conflict = null;
    tab.issue = "";
    tab.announcedDirty = tab.dirty;
    model.onDidChangeContent((event) => {
      if (tab.dirty !== tab.announcedDirty) {
        tab.announcedDirty = tab.dirty;
        this.changed("tabs");
      } else if (event.isEolChange) this.changed("status");
    });
    model.onDidChangeLanguage(() => this.changed("status"));
    model.onDidChangeOptions(() => this.changed("status"));
    for (const slot of attached) this.bind(slot, tab);
  }

  open(file: FileRef) {
    const cursor = "relative" in file ? file.cursor : undefined;
    const existing = this.find(file);
    if (this.reserved.has(keyOf(file)) && !(cursor && existing))
      return message("Finishing the save for this file.");
    if (existing) {
      if (cursor && this.active === existing) this.bookmark();
      else if (cursor && (this.left.tab === existing || this.right?.tab === existing)) {
        // Go to an already visible pane without replacing its neighbour.
        this.bookmark();
        this.focusPane(this.left.tab === existing ? 0 : 1, false);
      }
      this.activate(existing);
      this.refresh();
      if (cursor) void this.followPin(existing, cursor);
      return;
    }
    if (
      !this.right &&
      this.tabs.length === 1 &&
      !this.tabs[0].file &&
      !this.tabs[0].dirty &&
      !this.tabs[0].saving
    )
      this.remove(this.tabs[0]);
    // An incoming pin is a one-time location. It must not become a saved
    // view or move the cursor later if the player switches away mid-read.
    const tab = new Tab(cursor && "relative" in file ? { relative: file.relative } : file);
    this.tabs.push(tab);
    this.activate(tab);
    if (cursor) void this.followPin(tab, cursor);
  }

  private async followPin(tab: Tab, cursor: Cursor) {
    const editor = this.editor;
    const navigation = this.navigation;
    const ticket = tab.ticket;
    const original = tab.model;
    const reveal = (model: ed.ITextModel) => {
      const point = model.validatePosition({ lineNumber: cursor.line, column: cursor.column });
      editor.setPosition(point);
      editor.revealPositionInCenterIfOutsideViewport(point);
      tab.cursor = { line: point.lineNumber, column: point.column };
      return point;
    };
    // A live buffer takes priority, including edits made since the pin was
    // created. No disk response is needed to navigate inside that buffer.
    const point = original ? reveal(original) : null;
    if (!tab.reading || tab.dirty) return;
    await tab.loading;
    if (
      this.navigation !== navigation ||
      this.active !== tab ||
      this.editor !== editor ||
      this.comparing ||
      tab.ticket !== ticket ||
      !tab.model ||
      tab.model === original
    )
      return;
    if (point) {
      // A clean open model was refreshed from disk. Only apply the original
      // coordinates again if the player hasn't moved the caret in the meantime.
      const expected = tab.model.validatePosition(point);
      const now = editor.getPosition();
      if (now?.lineNumber !== expected.lineNumber || now.column !== expected.column) return;
    }
    reveal(tab.model);
  }

  // A disk search may complete after edits or a tab switch. Only apply
  // its coordinates to the exact saved version from the result.
  async jump(relative: string, location?: Cursor & { endColumn?: number; hash?: string }) {
    if (this.active?.key === keyOf({ relative }) && location) this.bookmark();
    this.open({ relative });
    const tab = this.active;
    if (!tab || tab.key !== keyOf({ relative }) || !location) return;
    const navigation = this.navigation;
    await tab.loading;
    if (this.navigation !== navigation || this.active !== tab || !tab.model || this.comparing) return;
    if (location.hash && (tab.revision.hash !== location.hash || tab.dirty || tab.issue)) {
      return message(
        tab.dirty
          ? "This tab has unsaved edits. Use Find in loaded tabs."
          : "The file changed. Refresh the project search.",
        4700,
      );
    }
    const point = tab.model.validatePosition({ lineNumber: location.line, column: location.column });
    const target = tab.model.validatePosition({
      lineNumber: location.line,
      column: location.endColumn ?? location.column,
    });
    const range = {
      startLineNumber: point.lineNumber,
      startColumn: point.column,
      endLineNumber: target.lineNumber,
      endColumn: target.column,
    };
    this.editor.setSelection(range);
    this.editor.revealRangeInCenterIfOutsideViewport(range);
    this.focus();
  }
  private rememberVisit(list: Visit[]) {
    const tab = this.active;
    if (!tab?.model) return;
    const point = this.editor.getPosition();
    if (!point) return;
    const tail = list.at(-1);
    if (
      tail?.tab === tab &&
      tail.point.lineNumber === point.lineNumber &&
      tail.point.column === point.column
    )
      return;
    list.push({ tab, point });
    if (list.length > 64) list.shift();
  }
  bookmark() {
    this.rememberVisit(this.previous);
    this.next.length = 0;
  }
  navigate(forward: boolean) {
    const source = forward ? this.next : this.previous;
    const other = forward ? this.previous : this.next;
    while (source.length) {
      const { tab, point } = source.pop()!;
      if (!tab.model || !this.tabs.includes(tab)) continue;
      const current = this.editor.getPosition();
      if (
        this.active === tab &&
        current?.lineNumber === point.lineNumber &&
        current.column === point.column
      )
        continue;
      this.rememberVisit(other);
      this.activate(tab, true, false);
      const target = tab.model.validatePosition(point);
      this.editor.setPosition(target);
      this.editor.revealPositionInCenterIfOutsideViewport(target);
      this.focus();
      return;
    }
    message(forward ? "No later location." : "No earlier location.", 1600);
  }

  remember() {
    // Store both cursors. The focused pane supplies the single-tab fallback
    // when the same file is visible at two independent positions.
    const ordered = this.side ? this.slots() : this.slots().reverse();
    for (const slot of ordered) {
      const tab = slot.tab;
      if (!tab?.model) continue;
      const point = (slot === this.current ? this.textEditor : slot.editor).getPosition();
      if (point) tab.cursor = { line: point.lineNumber, column: point.column };
    }
  }

  private spot(slot: Slot): Spot {
    const point = slot.tab?.model ? slot.editor.getPosition() : null;
    if (!point) return slot.resume ?? { line: 1, column: 1, top: 0 };
    return {
      line: point.lineNumber,
      column: point.column,
      top: Math.round(slot.editor.getScrollTop()),
    };
  }

  layout(ratio: number, follow: boolean, previewTop: number): Layout | undefined {
    const first = this.left.tab;
    const second = this.right?.tab ?? this.preview;
    if (!first?.file || first.fresh || !second?.file || second.fresh) return;
    const saved = this.tabs.filter((tab) => tab.file && !tab.fresh);
    const left = saved.indexOf(first);
    const right = saved.indexOf(second);
    if (left < 0 || right < 0) return;
    const a = this.spot(this.left);
    const b = this.right
      ? this.spot(this.right)
      : {
          line: second.cursor?.line ?? 1,
          column: second.cursor?.column ?? 1,
          top: Math.round(previewTop),
        };
    return {
      mode: this.right ? "split" : "markdown",
      left,
      right,
      focus: this.side,
      ratio: Math.round(ratio),
      follow,
      aLine: a.line,
      aColumn: a.column,
      aTop: a.top,
      bLine: b.line,
      bColumn: b.column,
      bTop: b.top,
    };
  }

  focusPane(side: 0 | 1, focus = true) {
    if (side && !this.right) return;
    if (this.side !== side) {
      ++this.navigation;
      // A comparison belongs to the pane where it was opened. Switching
      // sides must never retarget a result, a selection or a Save Copy action.
      this.uncompare();
      this.remember();
      this.side = side;
      this.changed("tabs");
    }
    if (focus) this.focus();
  }

  split(editor: ed.IStandaloneCodeEditor, tab = this.active, layout?: Layout) {
    if (!tab || !this.tabs.includes(tab)) return;
    ++this.navigation;
    this.uncompare();
    this.remember();
    this.join(false, false);
    const resume = layout
      ? { line: layout.bLine, column: layout.bColumn, top: layout.bTop }
      : undefined;
    if (!resume && tab === this.left.tab && tab.model) tab.otherView = this.left.editor.saveViewState();
    this.right = { editor, tab, resume, viewKey: "otherView" };
    this.bind(this.right, tab);
    this.side = layout?.focus ?? 1;
    this.changed("tabs");
    this.focus();
    if (!tab.model && !tab.reading) void this.read(tab);
  }

  markdown(tab: Tab) {
    if (!this.tabs.includes(tab)) return;
    ++this.navigation;
    this.uncompare();
    // If the right pane already holds this source, leave the other working
    // file intact on the left. Preview always remains pinned to its own tab.
    this.join(false, false);
    this.preview = tab;
    this.changed("tabs");
    this.focus();
    if (!tab.model && !tab.reading) void this.read(tab);
  }

  join(keepRight = this.side === 1, announce = true) {
    if (!this.sideBySide) return;
    ++this.navigation;
    this.uncompare();
    this.remember();
    this.preview = null;
    this.side = 0;
    const other = this.right;
    if (other?.tab) {
      const tab = other.tab;
      if (tab.model) tab.otherView = other.editor.saveViewState();
      other.editor.setModel(null);
      this.right = undefined;
      if (keepRight) {
        const previous = this.left.tab;
        if (previous?.model) previous.view = this.left.editor.saveViewState();
        this.left.resume = other.resume;
        this.left.tab = tab;
        tab.view = tab.otherView;
        this.bind(this.left, tab);
      }
    }
    if (announce) {
      this.changed("tabs");
      this.focus();
    }
  }

  swap() {
    const a = this.left.tab;
    const b = this.right?.tab;
    if (!this.right || !a || !b || this.comparing) return;
    ++this.navigation;
    this.remember();
    const viewA = this.left.editor.saveViewState();
    const viewB = this.right.editor.saveViewState();
    const resumeA = this.left.resume;
    this.left.resume = this.right.resume;
    this.right.resume = resumeA;
    a.otherView = viewA;
    b.view = viewB;
    this.left.tab = b;
    this.right.tab = a;
    this.bind(this.left, b);
    this.bind(this.right, a);
    this.side = this.side ? 0 : 1;
    this.changed("tabs");
    this.focus();
  }

  reopen() {
    while (this.closed.length) {
      const entry = this.closed.pop()!;
      if (this.find(entry.file) || this.reserved.has(keyOf(entry.file))) continue;
      this.open("relative" in entry.file ? { relative: entry.file.relative } : entry.file);
      if (this.active?.key === keyOf(entry.file)) this.active.view = entry.view;
      return;
    }
    message("No recently closed files.");
  }

  // Search loaded models directly. This includes unsaved edits and island
  // copies without indexing additional files or sending text to the host.
  search(query: string, limit = 72) {
    const loaded = this.tabs.filter((tab) => tab.model);
    const hits: SearchHit[] = [];
    const result = { hits, loaded: loaded.length, limited: false };
    if (!query || !loaded.length) return result;
    const order = this.active?.model
      ? [this.active, ...loaded.filter((t) => t !== this.active)]
      : loaded;
    for (const tab of order) {
      const model = tab.model!;
      const version = model.getAlternativeVersionId();
      const matches = model.findMatches(
        query,
        false,
        false,
        false,
        null,
        false,
        limit + 1 - hits.length,
      );
      for (const { range } of matches) {
        if (hits.length === limit) return { ...result, limited: true };
        hits.push({ tab, model, version, range });
      }
    }
    return result;
  }

  reveal(hit: SearchHit) {
    const { tab, model, version, range } = hit;
    if (
      !this.tabs.includes(tab) ||
      tab.model !== model ||
      model.getAlternativeVersionId() !== version
    ) {
      this.focus();
      return message("The text changed. Search again to update the results.");
    }
    if (tab === this.active) this.bookmark();
    this.activate(tab, false);
    this.editor.setSelection(range);
    this.editor.revealRangeInCenterIfOutsideViewport(range);
    this.focus();
  }

  async newFile() {
    const path = await this.pickName("New file", "Start editing", "");
    if (!path) return this.focus();
    if (
      !this.right &&
      this.tabs.length === 1 &&
      !this.tabs[0].file &&
      !this.tabs[0].dirty &&
      !this.tabs[0].saving
    )
      this.remove(this.tabs[0]);
    const tab = new Tab({ relative: path });
    this.tabs.push(tab);
    this.install(tab, "", "", true);
    this.activate(tab);
  }

  private pickName(title: string, accept: string, value: string) {
    return select({
      title,
      hint: "src/example.ts",
      value,
      accept,
      describe: saveHint,
      validate: (input) => {
        const path = relativePath(input);
        const ref = { relative: path };
        if (this.find(ref) || this.reserved.has(keyOf(ref)))
          throw new Error("This path is already open.");
        return path;
      },
    });
  }

  private bind(slot: Slot, tab: Tab) {
    const editor = slot.editor;
    editor.setModel(tab.model);
    if (!tab.model) return;
    const cursor = slot.resume ?? tab.cursor;
    const state = tab[slot.viewKey];
    if (!slot.resume && state) editor.restoreViewState(state);
    else if (cursor) {
      const point = tab.model.validatePosition({ lineNumber: cursor.line, column: cursor.column });
      editor.setPosition(point);
      if (slot.resume) editor.setScrollTop(slot.resume.top, ed.ScrollType.Immediate);
      else editor.revealPositionInCenterIfOutsideViewport(point);
    }
    slot.resume = undefined;
  }
  focus() {
    if (!document.querySelector("dialog[open]") && !this.reviewPath) this.textEditor.focus();
  }
  // A file operation can finish after the player switches to the terminal,
  // a search field or another work corner. Keep the new keyboard target.
  private focusIfVacant(tab: Tab) {
    if (
      this.active === tab &&
      tab.model &&
      !this.diff &&
      document.activeElement === document.body &&
      document.hasFocus?.()
    )
      this.focus();
  }
  activate(tab: Tab, checkDisk = true, history = true) {
    if (!this.tabs.includes(tab)) return;
    ++this.navigation;
    this.uncompare();
    if (this.active === tab) {
      this.focus();
      return;
    }
    if (history) this.bookmark();
    this.remember();
    const slot = this.current;
    if (slot.tab?.model) slot.tab[slot.viewKey] = slot.editor.saveViewState();
    if (slot.tab) slot.resume = undefined;
    slot.tab = tab;
    this.bind(slot, tab);
    this.changed("tabs");
    this.focus();
    if (!tab.model && !tab.reading) void this.read(tab);
    // Check hidden dirty tabs for external changes too. An already reported
    // conflict stays available for immediate review at its original hash.
    else if (
      checkDisk &&
      tab.model &&
      !tab.conflict &&
      !tab.reading &&
      !tab.saving &&
      !tab.fresh &&
      tab.file
    )
      void this.read(tab);
  }

  // Refresh every visible file on return, deduplicating a shared model.
  // Existing dirty buffers always require explicit conflict resolution.
  refresh() {
    if (this.diff) return;
    for (const tab of new Set([this.left.tab, this.right?.tab, this.preview])) {
      if (tab?.model && tab.file && !tab.reading && !tab.saving && !tab.fresh) void this.read(tab);
    }
  }
  read(tab: Tab, discard = false) {
    // Any explicit reread retires the snapshot being reviewed.
    if (this.diff?.resolution?.tab === tab) this.uncompare();
    const pending = this.fetch(tab, discard);
    tab.loading = pending;
    return pending;
  }
  private async fetch(tab: Tab, discard = false) {
    if (!tab.file) return;
    const serial = ++tab.ticket;
    const before = tab.model?.getAlternativeVersionId();
    tab.reading = true;
    this.changed("status");
    try {
      const data = await this.host.request("read", locator(tab.file));
      if (tab.ticket !== serial) return;
      tab.issue = "";
      if (tab.model && tab.revision.hash === data.hash && !discard) {
        tab.conflict = null;
        return;
      }
      const changedAgain = tab.model?.getAlternativeVersionId() !== before;
      if (tab.dirty && (!discard || changedAgain)) {
        tab.conflict = data;
        return;
      }
      this.install(tab, data.text, data.hash);
    } catch (error) {
      if (tab.ticket === serial) {
        tab.issue = textOf(error);
        if (tab.conflict) tab.conflict = "unavailable";
      }
    } finally {
      if (tab.ticket === serial) {
        tab.reading = false;
        // A matching disk revision can clear the last conflict after undo.
        // Keep the next dirty transition visible to the host session.
        tab.announcedDirty = tab.dirty;
        this.changed("tabs");
        // Monaco cannot focus a pane before its first model arrives.
        this.focusIfVacant(tab);
      }
    }
  }
  async reload(tab: Tab) {
    if (tab.saving || tab.reading) return;
    if (tab.dirty) {
      const choice = await confirmChoice(
        "Reload " + tab.label + "?",
        "Your edits will be replaced by the file on disk.",
        "Reload",
      );
      if (choice !== "positive") return;
    }
    await this.read(tab, true);
  }

  async save(tab = this.active, asNew = false): Promise<boolean> {
    if (!tab?.model) return false;
    if (this.reviewPath) {
      message("Return to editing before saving.");
      return false;
    }
    while (tab.saving) {
      if (!(await tab.saving)) return false;
    }
    if (!this.tabs.includes(tab)) return false;
    if (tab.conflict && !asNew) {
      // Save all, closing a tab and copying to pockets cannot approve replacing
      // a disk edit. Only the explicit comparison action has that authority.
      if (this.active === tab && !this.resolving) this.compare(tab);
      return false;
    }
    if (tab.file && !tab.dirty && !asNew) return true;
    let target = tab.file;
    if (!target || asNew) {
      this.namingSaves++;
      let relative: string | null;
      try {
        relative = await this.pickName(
          asNew ? "Save a copy" : "Save file",
          "Save",
          tab.file ? tab.label : "",
        );
      } finally {
        this.namingSaves--;
      }
      if (!relative || !this.tabs.includes(tab)) {
        this.focus();
        return false;
      }
      target = { relative };
    }
    return this.persist(tab, target);
  }

  async saveResult(): Promise<boolean> {
    const review = this.diff?.resolution;
    if (!review || this.confirmingResult) return false;
    const { tab, file, model, hash } = review;
    const current = () =>
      this.diff?.resolution === review &&
      this.active === tab &&
      tab.file === file &&
      tab.model === model &&
      tab.conflict !== "unavailable" &&
      tab.conflict?.hash === hash &&
      !tab.reading &&
      !tab.saving;
    if (!current()) return false;
    const version = model.getAlternativeVersionId();
    this.confirmingResult = true;
    try {
      const answer = await confirmChoice(
        "Save result to " + tab.path + "?",
        "This replaces the disk version you reviewed. Any changes missing from your result will be lost. If the file changed again, the save will stop.",
        "Save result",
      );
      if (answer !== "positive") {
        this.focus();
        return false;
      }
      if (!current() || model.getAlternativeVersionId() !== version) {
        message("The result changed. Review it again before saving.");
        return false;
      }
      return await this.persist(tab, file, review);
    } finally {
      this.confirmingResult = false;
    }
  }

  private async persist(tab: Tab, target: FileRef, review?: Resolution) {
    const promise = this.write(tab, target, review);
    tab.saving = promise;
    this.changed("status");
    try {
      return await promise;
    } finally {
      tab.saving = null;
      tab.announcedDirty = tab.dirty;
      this.changed("tabs");
    }
  }
  private async write(tab: Tab, target: FileRef, review?: Resolution) {
    const model = tab.model!;
    const key = keyOf(target);
    const rename = key !== tab.key;
    const version = model.getAlternativeVersionId();
    const text = contents(model);
    // Invalidate a background refresh before committing a newer revision.
    ++tab.ticket;
    tab.reading = false;
    this.reserved.add(key);
    try {
      const payload = tab.revision.payload(target, text, rename);
      // Only this one approved write uses the reviewed disk hash. Do not
      // advance the tab's save point until the host acknowledges the write.
      if (review) payload.hash = review.hash;
      const result = await this.host.request("write", payload);
      if (rename) {
        // Monaco resource URIs are immutable. Only a change of file identity
        // needs a replacement model; ordinary saves retain the entire undo stack.
        const latest = contents(model);
        tab.file = target;
        this.install(tab, latest, result.hash);
        if (latest !== text) tab.revision.committed(-1, result.hash);
      } else {
        tab.revision.committed(version, result.hash);
        tab.conflict = null;
        tab.issue = "";
      }
      if (review && this.diff?.resolution === review) this.uncompare();
      this.focusIfVacant(tab);
      this.changed("saved");
      message("Saved " + tab.label, 1700);
      return true;
    } catch (error) {
      tab.issue = textOf(error);
      // Never replay a rejected write with a new hash. A failed create can
      // point at an unrelated existing document, so do not reload it either.
      if (!rename && !tab.fresh && tab.file) {
        try {
          const disk = await this.host.request("read", locator(tab.file));
          if (review || disk.hash !== tab.revision.hash) {
            tab.conflict = disk;
            if (!review) tab.issue = "";
          }
          if (review && disk.hash !== review.hash) {
            tab.issue = "The file changed again. Compare the latest version with your result.";
          }
        } catch {
          // The reviewed version may no longer exist. Retire that snapshot
          // but keep the draft protected, even after undo to an old save point.
          if (review) tab.conflict = "unavailable";
        }
      }
      if (review && this.diff?.resolution === review) {
        this.uncompare();
        this.focusIfVacant(tab);
      }
      return false;
    } finally {
      this.reserved.delete(key);
    }
  }

  async makeSourcePin() {
    if (this.pinning) return;
    const tab = this.active;
    const file = tab?.file;
    if (!tab?.model || !file || !("relative" in file) || tab.fresh || this.comparing)
      return message("Open a saved project file to make a source pin.");
    if (tab.reading || tab.saving) return message("Wait for the file to finish updating.");
    if (tab.issue || tab.conflict)
      return message("Review the file on disk before making a source pin.");
    if (tab.dirty) return message("Save your edits before making a source pin.");
    const model = tab.model;
    const position = this.editor.getPosition();
    if (!position) return message("Place the cursor in the project file first.");
    const cursor = { line: position.lineNumber, column: position.column };
    const navigation = this.navigation;
    const version = model.getAlternativeVersionId();
    this.pinning = true;
    this.changed("status");
    try {
      const answer = await confirmChoice(
        "Make a source pin?",
        tab.path +
          " · Line " +
          cursor.line +
          ", column " +
          cursor.column +
          ". Open this shortcut from pockets to return to the same position in the live project file.",
        "Make source pin",
      );
      if (answer !== "positive") return this.focus();
      const current = this.editor.getPosition();
      if (
        this.navigation !== navigation ||
        this.active !== tab ||
        tab.file !== file ||
        tab.model !== model ||
        tab.reading ||
        tab.saving ||
        tab.issue ||
        tab.dirty ||
        tab.conflict ||
        this.comparing ||
        current?.lineNumber !== cursor.line ||
        current.column !== cursor.column ||
        model.getAlternativeVersionId() !== version
      )
        return message("The file or cursor changed. Check the position before making a source pin.");
      this.focus();
      await this.host.request("source_pin", { relative: file.relative, cursor });
      message("Source pin added to pockets.", 2300);
    } catch (error) {
      message(textOf(error), 4600);
    } finally {
      this.pinning = false;
      this.changed("status");
    }
  }

  async collect() {
    const tab = this.active;
    const file = tab?.file;
    if (this.collecting) return;
    if (!this.canCollect || !tab || !file || !("relative" in file))
      return message("Save a project file before copying it to pockets.");
    this.collecting = true;
    this.changed("status");
    try {
      if (tab.saving && !(await tab.saving)) return;
      if (tab.conflict) return message("Review the changes on disk before copying this file.");
      if (tab.dirty) {
        const choice = await confirmChoice(
          "Save " + tab.label + " first?",
          "Pockets hold a separate copy of the saved file. Later edits to this project stay here.",
          "Save and copy",
        );
        if (choice !== "positive" || this.active !== tab || tab.file !== file) return this.focus();
        if (!(await this.save(tab))) return;
      }
      if (
        this.active !== tab ||
        tab.file !== file ||
        tab.dirty ||
        tab.saving ||
        tab.issue ||
        tab.conflict
      )
        return message("The file changed. Check it before copying to pockets.");
      await this.host.request("collect", { relative: file.relative });
      message("Copying " + tab.label + " to pockets…", 2100);
    } catch (error) {
      message(textOf(error), 4600);
    } finally {
      this.collecting = false;
      this.changed("status");
    }
  }

  private revisit(tab: Tab) {
    if (this.active !== tab) this.activate(tab, false);
    if (tab.conflict && !this.resolving) this.compare(tab);
    else this.focus();
  }
  async saveAll() {
    for (const tab of [...this.tabs]) {
      if (tab.dirty && !(await this.save(tab))) {
        this.revisit(tab);
        break;
      }
    }
  }
  private remove(tab: Tab) {
    ++tab.ticket;
    if (this.right && (this.right.tab === tab || this.left.tab === tab))
      this.join(this.right.tab !== tab, false);
    if (this.preview === tab) this.preview = null;
    if (this.active === tab) {
      this.uncompare();
      this.editor.setModel(null);
      this.left.tab = null;
      this.left.resume = undefined;
    }
    tab.model?.dispose();
    this.previous = this.previous.filter((entry) => entry.tab !== tab);
    this.next = this.next.filter((entry) => entry.tab !== tab);
    this.tabs.splice(this.tabs.indexOf(tab), 1);
  }
  private archive(tab: Tab) {
    if (tab.model && tab.file && !tab.fresh) {
      const showing =
        this.active === tab ? this.current : this.slots().find((slot) => slot.tab === tab);
      const view = showing ? showing.editor.saveViewState() : (tab.view ?? tab.otherView);
      const previous = this.closed.findIndex((item) => keyOf(item.file) === tab.key);
      if (previous !== -1) this.closed.splice(previous, 1);
      this.closed.push({ file: tab.file, view });
      if (this.closed.length > 30) this.closed.shift();
    }
  }
  closeSaved(keep = false) {
    const retained = keep ? this.active : null;
    const targets = this.tabs.filter(
      (tab) => tab !== retained && !tab.dirty && !tab.saving && !tab.issue && !tab.conflict,
    );
    if (!targets.length) return message("No saved tabs to close.");
    for (const tab of targets) {
      this.archive(tab);
      this.remove(tab);
    }
    if (!this.tabs.length) this.scratch();
    else if (!this.active) this.activate(this.tabs[0]);
    else {
      this.changed("tabs");
      this.focus();
    }
  }
  async close(tab = this.active) {
    if (!tab) return;
    if (tab.saving && !(await tab.saving)) return;
    if (tab.dirty) {
      const answer = await confirmChoice(
        "Save changes to " + tab.label + "?",
        "Closing without saving will discard your edits.",
        "Save",
        "Discard",
      );
      if (answer === "cancel") return this.focus();
      if (answer === "positive" && (!(await this.save(tab)) || tab.dirty)) {
        this.revisit(tab);
        return;
      }
    }
    const i = this.tabs.indexOf(tab);
    if (i < 0) return;
    this.archive(tab);
    this.remove(tab);
    if (!this.tabs.length) this.scratch();
    else if (!this.active) this.activate(this.tabs[Math.min(i, this.tabs.length - 1)]);
    else this.changed("tabs");
  }

  compare(tab: Tab) {
    if (this.active !== tab || !tab.file || !tab.model || tab.fresh) return;
    if (tab.conflict === "unavailable")
      return message("Read the file again or save your result as a copy.");
    if (!tab.conflict?.hash) return;
    if (tab.saving || tab.reading) return message("Wait for this file to finish updating.");
    this.uncompare();
    const disk = tab.conflict;
    this.showComparison(
      ed.createModel(disk.text, tab.model.getLanguageId()),
      tab.model,
      ["Disk", "Your result"],
      { resolution: { tab, file: tab.file, model: tab.model, hash: disk.hash } },
    );
  }
  inspect(relative: string, details: Comparison) {
    this.uncompare();
    const language = describeLanguage(relative);
    const original = ed.createModel(details.original, language);
    const modified = ed.createModel(details.modified, language);
    this.showComparison(original, modified, details.labels, { path: relative });
    byId("diff-open").hidden = !details.openable;
  }
  private showComparison(
    original: ed.ITextModel,
    modified: ed.ITextModel,
    labels: [string, string],
    context: { path: string } | { resolution: Resolution },
  ) {
    ++this.navigation;
    const path = "path" in context ? context.path : undefined;
    const resolution = "resolution" in context ? context.resolution : undefined;
    byId("comparison").hidden = false;
    byId("diff-original").textContent = labels[0];
    byId("diff-updated").textContent = labels[1];
    byId("diff-path").textContent = path ?? this.active?.path ?? "";
    byId("diff-path").title = byId("diff-path").textContent ?? "";
    byId("diff-open").hidden = true;
    const diff = ed.createDiffEditor(byId("diff-editor"), {
      automaticLayout: true,
      readOnly: !resolution,
      originalEditable: false,
      renderMarginRevertIcon: !!resolution,
      renderSideBySide: true,
      minimap: { enabled: false },
      links: false,
      fontSize: this.editor.getOption(ed.EditorOption.fontSize),
      fontFamily: this.editor.getOption(ed.EditorOption.fontFamily),
      ignoreTrimWhitespace: false,
      diffWordWrap: "on",
      lineNumbersMinChars: 2,
      lineDecorationsWidth: 6,
      renderOverviewRuler: false,
      renderIndicators: true,
      scrollBeyondLastLine: false,
      useInlineViewWhenSpaceIsLimited: true,
      originalAriaLabel: labels[0],
      modifiedAriaLabel: labels[1],
    });
    this.diff = { editor: diff, original, snapshot: path ? modified : undefined, path, resolution };
    diff.setModel({ original, modified });
    if (resolution) {
      const position = this.editor.getPosition();
      if (position) diff.getModifiedEditor().setPosition(position);
      if (this.cursorChanged) diff.getModifiedEditor().onDidChangeCursorSelection(this.cursorChanged);
      this.focus();
    }
    this.changed("status");
  }
  resizeComparison(size: number) {
    this.diff?.editor.updateOptions({ fontSize: size });
  }
  navigateChange(next: boolean) {
    this.diff?.editor.goToDiff(next ? "next" : "previous");
  }
  findChanges() {
    void this.diff?.editor.getModifiedEditor().getAction("actions.find")?.run();
  }
  uncompare() {
    if (!this.diff) return;
    if (this.diff.resolution && this.diff.resolution.tab === this.active) {
      const point = this.diff.editor.getModifiedEditor().getPosition();
      if (point) {
        this.editor.setPosition(point);
        this.editor.revealPositionInCenterIfOutsideViewport(point);
      }
    }
    const diff = this.diff;
    this.diff = undefined;
    diff.editor.setModel(null);
    diff.editor.dispose();
    diff.original.dispose();
    diff.snapshot?.dispose();
    byId("comparison").hidden = true;
    this.changed("status");
  }
}
