// Narrow doubles for exercising the document controller without a WebView.
let nextModel = 0;
export const controls = { prompts: [], notices: [], models: new Map() };
export function message(text) {
  controls.notices.push(text);
}
export function textOf(error) {
  return error.message;
}
export function byId() {
  return {};
}
export async function confirmChoice(title, body, positive) {
  controls.confirm = { title, body, positive };
  return controls.prompts.shift() ?? "cancel";
}
export async function select(opts) {
  const result = await controls.prompts.shift();
  return result ? opts.validate(result) : null;
}
export const Uri = { from: ({ scheme, path }) => ({ toString: () => scheme + ":" + path }) };
export const editor = {
  registerEditorOpener() {},
  EndOfLinePreference: { TextDefined: 0 },
  ScrollType: { Immediate: 1 },
  createModel(text, lang, uri = Uri.from({ scheme: "temp", path: "/diff" })) {
    if (uri.toString() === "temp:/diff")
      uri = Uri.from({ scheme: "temp", path: "/diff" + controls.models.size });
    if (controls.models.has(uri.toString())) throw new Error("Model collision");
    let version = 1,
      notify = () => {};
    const model = {
      uri,
      getLanguageId: () => lang,
      // Monaco omits a leading BOM by default.
      getValue: (_eol, preserveBOM) => (preserveBOM ? text : text.replace(/^\uFEFF/, "")),
      findMatches(query, _editable, regex, matchCase, delimiters, _groups, cap) {
        if (regex || delimiters) throw Error("Unexpected search semantics");
        const result = [];
        const needle = matchCase ? query : query.toLowerCase();
        for (const [index, value] of text.split("\n").entries()) {
          const line = matchCase ? value : value.toLowerCase();
          let start = 0;
          while (start < line.length) {
            const position = line.indexOf(needle, start);
            if (position === -1) break;
            result.push({
              range: {
                startLineNumber: index + 1,
                endLineNumber: index + 1,
                startColumn: position + 1,
                endColumn: position + needle.length + 1,
              },
            });
            if (result.length === cap) return result;
            start = position + needle.length;
          }
        }
        return result;
      },
      id: String(++nextModel),
      getVersionId: () => version,
      getAlternativeVersionId: () => version,
      validatePosition(p) {
        return p;
      },
      onDidChangeLanguage() {},
      onDidChangeOptions() {},
      onDidChangeContent(fn) {
        notify = fn;
      },
      edit(value, next = version + 1) {
        version = next;
        text = value;
        notify({ isEolChange: false });
      },
      dispose() {
        controls.models.delete(uri.toString());
      },
    };
    controls.models.set(uri.toString(), model);
    return model;
  },
  EditorOption: { fontSize: "size" },
  createDiffEditor(_, options) {
    const result = view();
    const diff = {
      options,
      result,
      disposed: false,
      setModel(pair) {
        this.pair = pair;
        result.setModel(pair?.modified ?? null);
      },
      getModifiedEditor() {
        return result;
      },
      dispose() {
        this.disposed = true;
      },
    };
    controls.diff = diff;
    return diff;
  },
};
export function view() {
  return {
    model: null,
    position: 0,
    setModel(model) {
      if (this.model !== model) this.cursor = null;
      this.model = model;
      this.position = 0;
    },
    getOption() {
      return 14;
    },
    focus() {
      this.focused = true;
    },
    getPosition() {
      return this.cursor ?? null;
    },
    setPosition(point) {
      this.cursor = point;
    },
    getScrollTop() {
      return this.position;
    },
    setScrollTop(value) {
      this.position = value;
    },
    revealPositionInCenterIfOutsideViewport(point) {
      this.revealed = point;
    },
    setSelection(range) {
      this.selection = range;
    },
    revealRangeInCenterIfOutsideViewport(range) {
      this.revealed = range;
    },
    saveViewState() {
      return { position: this.position, cursor: this.cursor };
    },
    restoreViewState(data) {
      this.position = data.position;
      this.cursor = data.cursor;
    },
  };
}
