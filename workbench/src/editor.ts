import * as monaco from "monaco-editor";
import { monoFont } from "./terminal.ts";
import { byId, message } from "./picker.ts";
import type { Theme } from "./protocol.ts";

const workers: Record<string, string> = {
  typescript: "ts",
  javascript: "ts",
  json: "json",
  css: "css",
  scss: "css",
  less: "css",
  html: "html",
  handlebars: "html",
  razor: "html",
};

export function workerFor(label: string) {
  const name = Object.hasOwn(workers, label) ? workers[label] : "editor";
  const worker = new Worker("./" + name + ".worker.js", { name: "Puffin Bay " + name });
  worker.addEventListener("error", () =>
    message("Language assistance could not start for " + label + "."),
  );
  return worker;
}

function theme(dark: boolean): monaco.editor.IStandaloneThemeData {
  const background = dark ? "#17282b" : "#fffdf8";
  const foreground = dark ? "#e4e8df" : "#203b3c";
  const accent = dark ? "#88dbc5" : "#17685f";
  const tint = dark ? "#25413e" : "#e6f1e9";
  const lines = dark ? "#2b4447" : "#e3e7db";
  const weak = dark ? "#91a7a2" : "#697d76";
  const floating = dark ? "#203539" : "#fffdf8";
  return {
    base: dark ? "vs-dark" : "vs",
    inherit: true,
    rules: [
      { token: "comment", foreground: dark ? "94aaa2" : "62786c", fontStyle: "italic" },
      { token: "keyword", foreground: dark ? "ffa783" : "a34440" },
      { token: "number", foreground: dark ? "ffce89" : "a35818" },
      { token: "string", foreground: dark ? "a9db9a" : "3c6d36" },
      { token: "type", foreground: dark ? "8adada" : "12695e" },
      { token: "delimiter", foreground: dark ? "bdc9c4" : "536565" },
      { token: "tag", foreground: dark ? "ffb293" : "a44832" },
      { token: "attribute.name", foreground: dark ? "a2c9ff" : "2b6184" },
      { token: "identifier", foreground: dark ? "e4e8df" : "203b3c" },
    ],
    colors: {
      "editor.background": background,
      "editor.foreground": foreground,
      "editorGutter.background": background,
      "editorLineNumber.foreground": weak,
      "editorLineNumber.activeForeground": accent,
      "editor.selectionBackground": dark ? "#385b5e" : "#c2e4db",
      "editor.inactiveSelectionBackground": dark ? "#293d40" : "#e2eee8",
      "editor.lineHighlightBackground": dark ? "#203437" : "#f3f5ec",
      "editor.lineHighlightBorder": "#00000000",
      "editorIndentGuide.background1": lines,
      "editorIndentGuide.activeBackground1": weak,
      "editorWhitespace.foreground": weak + "85",
      "editorCursor.foreground": accent,
      "diffEditor.insertedLineBackground": dark ? "#2d72543f" : "#ccebd86b",
      "diffEditor.removedLineBackground": dark ? "#9c434542" : "#ffe0d49e",
      "diffEditor.insertedTextBackground": dark ? "#33856182" : "#a0ddbc91",
      "diffEditor.removedTextBackground": dark ? "#b04a4b83" : "#ffbaa9a3",
      "diffEditor.diagonalFill": lines,
      "editor.findMatchBackground": dark ? "#905c30" : "#ffd598",
      "editor.findMatchHighlightBackground": dark ? "#79513199" : "#ffe7b69e",
      "editorOverviewRuler.border": "#00000000",
      "editorWidget.background": floating,
      "editorWidget.foreground": foreground,
      "editorWidget.border": lines,
      "editorSuggestWidget.background": floating,
      "editorSuggestWidget.foreground": foreground,
      "editorSuggestWidget.selectedBackground": tint,
      "editorSuggestWidget.selectedForeground": foreground,
      "input.background": background,
      "input.foreground": foreground,
      "input.border": lines,
      "dropdown.background": floating,
      focusBorder: accent,
      "widget.shadow": dark ? "#00000055" : "#18363224",
    },
  };
}

export function createEditor() {
  globalThis.MonacoEnvironment = { getWorker: (_id, label) => workerFor(label) };
  const ts = monaco.typescript;
  for (const language of [ts.javascriptDefaults, ts.typescriptDefaults]) {
    language.setCompilerOptions({
      target: ts.ScriptTarget.ESNext,
      module: ts.ModuleKind.ESNext,
      moduleResolution: ts.ModuleResolutionKind.NodeJs,
      jsx: ts.JsxEmit.ReactJSX,
      allowJs: true,
      allowNonTsExtensions: true,
      allowSyntheticDefaultImports: true,
      noEmit: true,
      resolveJsonModule: true,
    });
    language.setEagerModelSync(true);
  }
  monaco.json.jsonDefaults.setDiagnosticsOptions({
    validate: true,
    enableSchemaRequest: false,
    allowComments: true,
  });
  // The host is the only way out of the workspace. Do not follow URLs from
  // source text, diagnostic hovers or terminal escape sequences.
  monaco.editor.registerLinkOpener({ open: () => true });
  document.addEventListener(
    "click",
    (e) => {
      if (e.target instanceof Element && e.target.closest("a")) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
    },
    true,
  );
  monaco.languages.register({ id: "gdscript", extensions: [".gd"], aliases: ["GDScript"] });
  monaco.languages.setLanguageConfiguration("gdscript", {
    comments: { lineComment: "#" },
    brackets: [
      ["{", "}"],
      ["(", ")"],
      ["[", "]"],
    ],
    autoClosingPairs: [
      ["(", ")"],
      ["[", "]"],
      ["{", "}"],
      ['"', '"'],
      ["'", "'"],
    ].map(([open, close]) => ({ open, close })),
    indentationRules: {
      increaseIndentPattern: /:\s*(?:#.*)?$/,
      decreaseIndentPattern: /^\s*(?:else|elif)\b/,
    },
  });
  monaco.languages.setMonarchTokensProvider("gdscript", {
    keywords:
      "and as assert await break breakpoint class class_name const continue elif else enum extends false for func if in is match not null or pass preload return self signal static super true var void while yield".split(
        " ",
      ),
    tokenizer: {
      root: [
        [/#.*$/, "comment"],
        [/@\w+/, "type.annotation"],
        [/\$\w+/, "type"],
        [/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/, "string"],
        [/\b\d+(?:\.\d+)?\b/, "number"],
        [/[A-Z][\w]*/, "type"],
        [/[a-z_]\w*/, { cases: { "@keywords": "keyword", "@default": "identifier" } }],
      ],
    },
  });
  monaco.editor.defineTheme("bay-light", theme(false));
  monaco.editor.defineTheme("bay-dark", theme(true));
  return makeEditor("editor", "Work corner editor");
}

export function makeEditor(id: string, label: string) {
  return monaco.editor.create(byId(id), {
    ariaLabel: label,
    model: null,
    theme: document.documentElement.dataset.theme === "dark" ? "bay-dark" : "bay-light",
    automaticLayout: true,
    autoIndent: "advanced",
    fontSize: 14,
    fontFamily: monoFont,
    fontLigatures: false,
    padding: { top: 14, bottom: 12 },
    scrollBeyondLastLine: false,
    links: false,
    minimap: { enabled: false },
    wordWrap: "off",
    stickyScroll: { enabled: false },
    renderLineHighlight: "all",
    renderLineHighlightOnlyWhenFocus: true,
    lineNumbersMinChars: 3,
    folding: true,
    smoothScrolling: false,
    occurrencesHighlight: "singleFile",
    matchBrackets: "always",
    bracketPairColorization: { enabled: true },
    lightbulb: { enabled: monaco.editor.ShowLightbulbIconMode.OnCode },
    scrollbar: { horizontalScrollbarSize: 10, verticalScrollbarSize: 11 },
  });
}

export function appearance(
  editor: monaco.editor.IStandaloneCodeEditor,
  theme: Theme,
  size: number,
  wrap: boolean,
) {
  document.documentElement.dataset.theme = theme;
  monaco.editor.setTheme("bay-" + theme);
  editor.updateOptions({ fontSize: size, wordWrap: wrap ? "on" : "off" });
}
