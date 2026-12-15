import type { Cursor, FileRef, Locator, Session, Theme } from "./protocol.ts";

export function nameOf(file: FileRef) {
  return "relative" in file ? file.relative.replaceAll("\\", "/").split("/").pop()! : file.name;
}
export function pathOf(file: FileRef) {
  return "relative" in file ? file.relative.replaceAll("\\", "/") : file.name;
}
export function locator(file: FileRef): Locator {
  return "relative" in file ? { relative: file.relative } : { asset: file.asset };
}
export function keyOf(file: FileRef) {
  return "relative" in file ? "file:" + pathOf(file).toLowerCase() : "asset:" + file.asset;
}
export function relativePath(input: string): string {
  const text = input.replaceAll("\\", "/");
  const utf8 = new TextEncoder();
  const invalid = /[<>:"|?*\u0000-\u001f]/;
  const device = /^(con|prn|aux|nul|conin\$|conout\$|clock\$|com[0-9¹²³]|lpt[0-9¹²³])(\.|$)/i;
  if (
    !text ||
    text
      .split("/")
      .some(
        (part) =>
          !part ||
          part === "." ||
          part === ".." ||
          part.toLowerCase() === ".git" ||
          utf8.encode(part).byteLength > 236 ||
          /[. ]$/.test(part) ||
          invalid.test(part) ||
          device.test(part),
      )
  ) {
    throw new Error("Enter a relative file path, such as src/notes.md.");
  }
  return text;
}

export function saveHint(input: string) {
  const path = input.replaceAll("\\", "/");
  const split = path.lastIndexOf("/");
  if (split > 0) {
    const folder = path.slice(0, split);
    try {
      relativePath(folder);
      return "Missing folders in “" + folder + "” will be created when you save.";
    } catch {
      return "Choose a folder inside this work corner.";
    }
  }
  return "Enter a project path. Missing folders are created on save.";
}

// Monaco columns are one-based UTF-16 offsets. Avoid cutting a surrogate
// pair at either edge of the preview.
export function matchPreview(line: string, from: number, to: number): [string, string, string] {
  const start = from - 1,
    end = to - 1;
  let left = Math.max(0, start - 26),
    right = Math.min(line.length, end + 42);
  if (left > 0 && /[\uDC00-\uDFFF]/.test(line.charAt(left))) left--;
  if (right < line.length && /[\uDC00-\uDFFF]/.test(line.charAt(right))) right++;
  return [
    (left ? "…" : "") + line.slice(left, start).trimStart(),
    line.slice(start, end),
    line.slice(end, right).trimEnd() + (right < line.length ? "…" : ""),
  ];
}

// Shift changes the printable key on most layouts. Prefer the physical
// number key, including the number pad, when a shortcut is requested.
export function shortcutNumber(code: string, key: string) {
  const digit = /^(?:Digit|Numpad)([1-9])$/.exec(code)?.[1] ?? key;
  return /^[1-9]$/.test(digit) ? Number(digit) : 0;
}

export function fontSize(value: number) {
  return Number.isFinite(value) ? Math.min(28, Math.max(10, Math.round(value))) : 14;
}
export function lineColumn(input: string): [number, number] {
  const match = /^:?\s*(\d+)\s*(?:[:,]\s*(\d+))?\s*$/.exec(input);
  if (!match || Number(match[1]) < 1 || Number(match[2]) < 1)
    throw new Error("Use a line number, or line:column.");
  return [Number(match[1]), Number(match[2] || 1)];
}

// File names in the Windows project contain no colons. Only treat a
// trailing number as a location when it follows a nonempty path.
export function quickLocation(input: string) {
  const match = /^(.+?):(\d*)(?::(\d*))?$/.exec(input);
  if (!match) return { query: input };
  const line = Number(match[2]) || 1;
  const column = Number(match[3]) || 1;
  return {
    query: match[1],
    cursor: { line: Math.min(line, 8388609), column: Math.min(column, 8388609) },
  };
}

export function describeLanguage(fileName: string) {
  const name = fileName.toLowerCase();
  const ext = name.slice(name.lastIndexOf(".") + 1);
  const languages: Record<string, string> = {
    ts: "typescript",
    tsx: "typescript",
    mts: "typescript",
    cts: "typescript",
    js: "javascript",
    mjs: "javascript",
    cjs: "javascript",
    jsx: "javascript",
    json: "json",
    jsonc: "json",
    jsonl: "plaintext",
    json5: "json",
    html: "html",
    htm: "html",
    css: "css",
    scss: "scss",
    less: "less",
    xml: "xml",
    svg: "xml",
    md: "markdown",
    markdown: "markdown",
    mdx: "markdown",
    yaml: "yaml",
    yml: "yaml",
    py: "python",
    pyw: "python",
    rs: "rust",
    go: "go",
    cs: "csharp",
    c: "c",
    h: "cpp",
    cpp: "cpp",
    cc: "cpp",
    hpp: "cpp",
    java: "java",
    kts: "kotlin",
    kt: "kotlin",
    sql: "sql",
    php: "php",
    ini: "ini",
    toml: "ini",
    lua: "lua",
    rb: "ruby",
    sh: "shell",
    bash: "shell",
    zsh: "shell",
    ps1: "powershell",
    bat: "bat",
    cmd: "bat",
    swift: "swift",
    dockerfile: "dockerfile",
    gd: "gdscript",
    gdshader: "cpp",
    tscn: "ini",
    tres: "ini",
    godot: "ini",
    vue: "html",
    svelte: "html",
    env: "ini",
    conf: "ini",
    cfg: "ini",
    log: "plaintext",
    txt: "plaintext",
  };
  return Object.hasOwn(languages, ext) ? languages[ext] : "plaintext";
}

// Favor a matching file name, contiguous letters and path / word boundaries.
// Only sort the best candidates, even when the host has indexed a large project.
export function fuzzyScore(name: string, query: string): number {
  const path = name.toLowerCase().replaceAll("\\", "/");
  const tail = path.lastIndexOf("/") + 1;
  if (!query) return 0;
  const exact = path.lastIndexOf(query);
  if (exact >= 0) {
    const bonus =
      path === query
        ? 800
        : path.slice(tail) === query
          ? 720
          : exact === tail
            ? 620
            : exact >= tail
              ? 550
              : exact === 0
                ? 510
                : 480;
    return bonus - Math.min(path.length - query.length, 380) * 0.21;
  }
  function align(start: number) {
    let previous = -1,
      score = 0;
    for (const ch of query) {
      const i = path.indexOf(ch, start);
      if (i < 0) return -Infinity;
      if (i === 0 || /[\/ ._-]/.test(path[i - 1])) score += 12;
      if (previous >= 0) score += i === previous + 1 ? 11 : -Math.min(13, i - previous - 1);
      if (i >= tail) score += 3;
      start = i + ch.length;
      previous = i;
    }
    return Math.min(375, score) - path.length * 0.045;
  }
  return Math.max(align(0), tail ? align(tail) + 16 : -Infinity);
}
export function rank(names: readonly string[], input: string, limit = 72) {
  const query = input.toLowerCase().replaceAll("\\", "/").trim();
  if (!query) return names.slice(0, limit);
  const best: Array<{ name: string; score: number }> = [];
  for (const name of names) {
    const score = fuzzyScore(name, query);
    if (!Number.isFinite(score) || (best.length === limit && best.at(-1)!.score >= score)) continue;
    let lo = 0,
      hi = best.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (best[mid].score >= score) lo = mid + 1;
      else hi = mid;
    }
    best.splice(lo, 0, { score, name });
    if (best.length > limit) best.pop();
  }
  return best.map((hit) => hit.name);
}

export type State = {
  file: FileRef | null;
  fresh: boolean;
  dirty: boolean;
  saving?: Promise<boolean> | null;
  cursor?: Cursor;
};
export function snapshot(tabs: State[], current: State | null, theme: Theme, font: number): Session {
  const files: FileRef[] = [];
  let index = 0;
  for (const tab of tabs) {
    // Keep unnamed / uncreated drafts in memory. Never try to re-read a path
    // that has not been successfully written to disk.
    if (!tab.file || tab.fresh) continue;
    if (tab === current) index = files.length;
    files.push(tab.cursor ? { ...tab.file, cursor: tab.cursor } : tab.file);
  }
  // Ctrl+Z during a write can match the old save point until the host
  // commits a different one. A clean Save a copy also needs time to finish.
  const dirty = tabs.some((tab) => tab.dirty || !!tab.saving);
  return { files, current: index, theme, fontSize: font, dirty };
}

export class SessionDispatch {
  private previous = "";
  private publish: (data: Session) => Promise<unknown>;
  constructor(publish: (data: Session) => Promise<unknown>) {
    this.publish = publish;
  }
  async update(session: Session, force = false) {
    const key = JSON.stringify(session);
    if (!force && this.previous === key) return;
    this.previous = key;
    try {
      await this.publish(session);
    } catch (error) {
      if (this.previous === key) this.previous = "";
      throw error;
    }
  }
}

// Capture exactly the version that entered a write. A later edit must
// stay dirty even if the original save finishes after it.
export class Revision {
  private clean = 0;
  hash = "";
  fresh = false;
  constructor(hash: string, version: number, fresh = false) {
    this.clean = version;
    this.hash = hash;
    this.fresh = fresh;
  }
  dirty(now: number) {
    return this.fresh || this.clean !== now;
  }
  payload(target: FileRef, text: string, create = false) {
    return {
      ...locator(target),
      text,
      hash: create || this.fresh ? "" : this.hash,
      ...(create || this.fresh ? { create: true as const } : {}),
    };
  }
  committed(version: number, hash: string) {
    this.hash = hash;
    this.clean = version;
    this.fresh = false;
  }
}
