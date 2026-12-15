import { keyOf, relativePath } from "./core.ts";
import type { Draft, FileRef } from "./protocol.ts";

const ITEM_LIMIT = 8 * 1024 * 1024;
const TOTAL_LIMIT = 16 * 1024 * 1024;
const MAX_TABS = 64;

export class DraftError extends Error {}

const brokenUnicode = /[\ud800-\udfff]/u;

// A cursor is stored separately. Keep only the original host locator and
// display name. A project path can never become an island asset or vice versa.
function draftFile(file: FileRef | null): FileRef | null {
  if (file === null) return null;
  if (!file || typeof file !== "object") throw new DraftError("Invalid draft location.");
  if (
    "relative" in file &&
    !("asset" in file) &&
    typeof file.relative === "string" &&
    !brokenUnicode.test(file.relative)
  ) {
    try {
      relativePath(file.relative);
    } catch {
      throw new DraftError("A draft path is not valid in this corner.");
    }
    return { relative: file.relative };
  }
  if (
    "asset" in file &&
    !("relative" in file) &&
    typeof file.asset === "string" &&
    typeof file.name === "string" &&
    file.asset &&
    file.name &&
    !brokenUnicode.test(file.asset) &&
    !brokenUnicode.test(file.name) &&
    !/[\\/\u0000-\u001f]/.test(file.asset + file.name)
  )
    return { asset: file.asset, name: file.name };
  throw new DraftError("Invalid draft location.");
}

// Bound the entire batch before installing any models or sending any text.
// Iteration stops at the first error, including an oversized live buffer.
export function checkedDrafts(source: Iterable<Draft>): Draft[] {
  const seen = new Set<string>();
  const items: Draft[] = [];
  const utf8 = new TextEncoder();
  let active = false;
  let bytes = 0;
  for (const item of source) {
    if (items.length >= MAX_TABS) throw new DraftError("Keep up to 64 drafts per work corner.");
    if (
      !item ||
      typeof item.text !== "string" ||
      typeof item.hash !== "string" ||
      typeof item.fresh !== "boolean" ||
      typeof item.active !== "boolean" ||
      !Number.isSafeInteger(item.cursor?.line) ||
      item.cursor.line < 1 ||
      !Number.isSafeInteger(item.cursor?.column) ||
      item.cursor.column < 1
    )
      throw new DraftError("The draft information is incomplete.");
    const file = draftFile(item.file);
    if (
      brokenUnicode.test(item.hash) ||
      item.fresh !== (item.hash === "") ||
      (!file && !item.fresh) ||
      (item.fresh && file && "asset" in file)
    )
      throw new DraftError("A draft has an invalid saved version.");
    const key = file ? keyOf(file) : "scratch";
    if (seen.has(key) || (item.active && active))
      throw new DraftError("The draft list contains conflicting tabs.");
    seen.add(key);
    active ||= item.active;

    // UTF-16 strings with lone surrogates cannot be represented losslessly
    // by the native UTF-8 host. Never replace a character in a recovery copy.
    if (brokenUnicode.test(item.text))
      throw new DraftError("A draft contains incomplete Unicode text.");
    const length = item.text.length > ITEM_LIMIT ? item.text.length : utf8.encode(item.text).length;
    if (length > ITEM_LIMIT) throw new DraftError("Each draft can contain up to 8 MiB of UTF-8 text.");
    bytes += length;
    if (bytes > TOTAL_LIMIT) throw new DraftError("Keep up to 16 MiB of drafts per work corner.");
    const { text, hash, fresh, active: selected, cursor } = item;
    items.push({
      file,
      text,
      hash,
      fresh,
      cursor: { line: cursor.line, column: cursor.column },
      active: selected,
    });
  }
  return items;
}
