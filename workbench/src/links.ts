import type { ILink, ILinkProvider, Terminal } from "@xterm/xterm";
import type { editor as ed } from "monaco-editor";

export type Review = (url: string, source: "Editor" | "Terminal" | "Markdown") => void;
export const MAX_ADDRESS = 4096;

/** Only an explicit, absolute address. No base URL, search fallback or implicit scheme. */
export function webAddress(text: string): string | undefined {
  if (!text || text.length > MAX_ADDRESS) return;
  // Reject browser normalizations that could hide credentials or change boundaries.
  if (/[\s\p{Cc}\p{Cf}\p{Cs}\\<>"\x60]|%(?:[01][\da-f]|7f|5c)|%(?![\da-f]{2})/iu.test(text)) return;
  const authority = /^https?:\/\/([^/?#]+)/i.exec(text)?.[1];
  if (!authority || authority.includes("@") || authority.endsWith(":")) return;
  try {
    const parsed = new URL(text);
    if (!parsed.hostname || parsed.username || parsed.password) return;
    // The serialized HTTP(S) URL is ASCII, including punycode and percent escapes.
    if (parsed.href.length <= MAX_ADDRESS) return parsed.href;
  } catch {
    return;
  }
}

type Address = { start: number; end: number; url: string };

// Trim prose wrappers without breaking an IPv6 host or a path such as /wiki/Foo_(bar).
function trimEnd(value: string) {
  const closers = new Map([
    ["(", ")"],
    ["[", "]"],
    ["{", "}"],
  ]);
  const balance = new Map<string, number>();
  for (const ch of value) {
    const end = closers.get(ch);
    if (end) balance.set(end, (balance.get(end) ?? 0) + 1);
    else if (ch === ")" || ch === "]" || ch === "}") {
      balance.set(ch, (balance.get(ch) ?? 0) - 1);
    }
  }
  let len = value.length;
  while (len > 0) {
    const ch = value[len - 1];
    const extra = balance.get(ch) ?? 0;
    if (extra < 0) balance.set(ch, extra + 1);
    else if (!".,;!?".includes(ch)) break;
    len--;
  }
  return value.slice(0, len);
}

/** UTF-16 offsets, matching both Monaco and the terminal's display-cell map. */
export function* addresses(text: string): Generator<Address> {
  const tokens = /(?:^|[\s"'\x60<({[=])(https?:\/\/[^\s"'\x60<>]+)/giu;
  for (const match of text.matchAll(tokens)) {
    if (match[1].length > MAX_ADDRESS + 8) continue;
    const candidate = trimEnd(match[1]);
    const url = webAddress(candidate);
    if (!url) continue;
    const start = match.index + match[0].length - match[1].length;
    yield { start, end: start + candidate.length, url };
  }
}

export function editorAddress(editor: Pick<ed.ICodeEditor, "getModel" | "getSelections">) {
  const model = editor.getModel();
  const ranges = editor.getSelections();
  if (!model || ranges?.length !== 1) return;
  const range = ranges[0];
  if (!range.isEmpty()) {
    // Never fall back to text near a rejected selection.
    if (
      range.startLineNumber !== range.endLineNumber ||
      range.endColumn - range.startColumn > MAX_ADDRESS
    )
      return;
    return webAddress(model.getValueInRange(range));
  }
  // Bound the read even on a single long line of generated code.
  const line = range.startLineNumber;
  const start = Math.max(1, range.startColumn - MAX_ADDRESS - 1);
  const text = model.getValueInRange({
    startLineNumber: line,
    startColumn: start,
    endLineNumber: line,
    endColumn: Math.min(model.getLineMaxColumn(line), range.startColumn + MAX_ADDRESS + 1),
  });
  const column = range.startColumn - start;
  for (const address of addresses(text)) {
    if (column >= address.start && column <= address.end) return address.url;
  }
}

export function ctrlReview(event: MouseEvent, open: () => void) {
  if (event.button !== 0 || !event.ctrlKey || event.altKey || event.shiftKey || event.metaKey) return;
  event.preventDefault();
  open();
}

/** Inspect only a bounded logical line of printed text, never terminal escape metadata. */
export function terminalLinks(term: Pick<Terminal, "buffer">, review: Review): ILinkProvider {
  return {
    provideLinks(y, receive) {
      const buffer = term.buffer.active;
      let first = y - 1;
      const limit = 16384;
      let previous = 0;
      while (buffer.getLine(first)?.isWrapped) {
        const line = buffer.getLine(--first);
        if (!line || (previous += line.length) > limit) return receive(undefined);
      }
      let text = "";
      const cells: { x: number; y: number; width: number }[] = [];
      let row = first;
      do {
        const line = buffer.getLine(row);
        if (!line || line.length + text.length > limit) return receive(undefined);
        for (let x = 0; x < line.length; x++) {
          const cell = line.getCell(x);
          if (!cell || !cell.getWidth()) continue;
          // A hidden cell invalidates the entire token. Wide glyphs and
          // combining sequences may use a different number of UTF-16 units.
          const chars = cell.isInvisible() ? "\0" : cell.getChars() || " ";
          if (text.length + chars.length > limit) return receive(undefined);
          const pos = { x: x + 1, y: row + 1, width: cell.getWidth() };
          for (let n = 0; n < chars.length; n++) cells.push(pos);
          text += chars;
        }
      } while (buffer.getLine(++row)?.isWrapped);

      const links: ILink[] = [];
      for (const { start, end, url } of addresses(text)) {
        const from = cells[start];
        const to = cells[end - 1];
        if (from.y > y || to.y < y) continue;
        links.push({
          text: text.slice(start, end),
          range: {
            start: { x: from.x, y: from.y },
            end: { x: to.x + to.width - 1, y: to.y },
          },
          activate: (event) => ctrlReview(event, () => review(url, "Terminal")),
        });
      }
      receive(links.length ? links : undefined);
    },
  };
}
