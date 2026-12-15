import { MAX_ADDRESS } from "./links.ts";
import { Lexer, type Token, type MarkedToken, type Tokens } from "marked";
import {
  MAX_PARTS,
  MAX_SOURCE,
  tooLarge,
  type Part,
  type Parsed,
  type PendingText,
} from "./markdown.ts";

// Parsing stays off the editor thread. Only typographic primitives cross the
// boundary. In particular the Marked HTML renderer is never used here.
const names: Record<string, string> = {
  amp: "&",
  quot: '"',
  apos: "'",
  lt: "<",
  gt: ">",
  nbsp: "\u00a0",
  copy: "©",
  reg: "®",
  hellip: "…",
  ndash: "–",
  mdash: "—",
  lsquo: "‘",
  rsquo: "’",
  ldquo: "“",
  rdquo: "”",
};
function unquote(text: string) {
  return text.replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|[a-z]{2,10});/gi, (original, code: string) => {
    if (!code.startsWith("#")) return Object.hasOwn(names, code) ? names[code] : original;
    const point =
      code[1]?.toLowerCase() === "x" ? Number.parseInt(code.slice(2), 16) : Number(code.slice(1));
    return point >= 32 && point <= 0x10ffff && (point < 0xd800 || point > 0xdfff)
      ? String.fromCodePoint(point)
      : original;
  });
}

function parse({ id, text }: PendingText): Parsed {
  if (typeof text !== "string" || text.length > MAX_SOURCE) return { id, blocks: [], issue: tooLarge };
  let budget = MAX_PARTS;
  // Many references can expand to one long shared destination. Bound the
  // total label text crossing from the parser as well as each address.
  let remainingLabels = MAX_SOURCE;
  const check = (depth: number) => {
    if (--budget < 0 || depth > 40) throw new RangeError();
  };
  function parts(tokens: Token[], depth: number) {
    const result: Part[] = [];
    for (const token of tokens) {
      const section = part(token as MarkedToken, depth);
      if (section !== null) result.push(section);
    }
    return result;
  }
  function part(token: MarkedToken, depth: number): Part | null {
    check(depth);
    switch (token.type) {
      case "space":
      case "def":
        return null;
      case "hr":
        return { kind: "rule" };
      case "br":
        return { kind: "break" };
      case "html":
        return token.block ? { kind: "raw", children: [token.raw.trimEnd()] } : token.raw;
      case "text":
        if ("tokens" in token && token.tokens)
          return { kind: "paragraph", children: parts(token.tokens, depth + 1) };
        return unquote(token.text);
      case "escape":
        return unquote(token.text);
      case "heading":
        return { kind: "heading", level: token.depth, children: parts(token.tokens, depth + 1) };
      case "paragraph":
        return { kind: "paragraph", children: parts(token.tokens, depth + 1) };
      case "blockquote":
        return { kind: "quote", children: parts(token.tokens, depth + 1) };
      case "em":
      case "strong":
        return { kind: token.type, children: parts(token.tokens, depth + 1) };
      case "del":
        return { kind: "strike", children: parts(token.tokens, depth + 1) };
      case "codespan":
        return { kind: "code", children: [unquote(token.text)] };
      case "code":
        return {
          kind: "fence",
          label: token.lang?.match(/^[a-zA-Z0-9#.+_-]{1,25}(?=\s|$)/)?.[0],
          children: [token.text],
        };
      case "link": {
        // Never promote a truncated prefix to a reviewable address.
        const label =
          token.href.length <= Math.min(remainingLabels, MAX_ADDRESS) ? token.href : undefined;
        remainingLabels -= label?.length ?? 0;
        return {
          kind: "link",
          label,
          children: parts(token.tokens, depth + 1),
        };
      }
      case "image":
        return { kind: "image", children: [unquote(token.text || "Image")] };
      case "list":
        return {
          kind: token.ordered ? "ordered" : "list",
          level: Number(token.start) || 1,
          children: parts(token.items, depth + 1),
        };
      case "list_item":
        return {
          kind: "item",
          checked: token.task ? !!token.checked : undefined,
          children: parts(token.tokens, depth + 1),
        };
      case "table": {
        const row = (cells: Tokens.TableCell[], header = false): Part => {
          check(depth);
          return {
            kind: header ? "header" : "row",
            children: cells.map((cell): Part => {
              check(depth);
              return {
                kind: header ? "column" : "cell",
                align: cell.align ?? undefined,
                children: parts(cell.tokens, depth + 1),
              };
            }),
          };
        };
        return {
          kind: "table",
          children: [row(token.header, true), ...token.rows.map((cells) => row(cells))],
        };
      }
    }
    return null;
  }
  const source = text.replace(/\r\n?/g, "\n");
  const result: Parsed = { id, blocks: [] };
  let offset = 0,
    line = 1;
  function upTo(next: number) {
    while (offset < next && offset < source.length) if (source.charCodeAt(offset++) === 10) line++;
  }
  for (const token of Lexer.lex(source, { gfm: true })) {
    // The lexer can omit reference definitions and blank lines.
    const at = source.indexOf(token.raw, offset);
    if (at >= 0) upTo(at);
    const content = part(token as MarkedToken, 0);
    if (content !== null) result.blocks.push({ line, content });
    upTo(offset + token.raw.length);
  }
  return result;
}

self.onmessage = (event: MessageEvent<PendingText>) => {
  const request = event.data;
  if (!request || typeof request.id !== "number") return;
  try {
    self.postMessage(parse(request));
  } catch {
    self.postMessage({
      id: request.id,
      blocks: [],
      issue: "This Markdown is too complex to preview. Simplify a nested section and try again.",
    });
  }
};
