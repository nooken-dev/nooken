/** A description of text and typography, never HTML or executable markup. */
export const MAX_SOURCE = 512 * 1024;
export const MAX_PARTS = 24000;
export type Part =
  | string
  | {
      kind:
        | "paragraph"
        | "heading"
        | "rule"
        | "quote"
        | "list"
        | "ordered"
        | "item"
        | "em"
        | "strong"
        | "strike"
        | "code"
        | "fence"
        | "break"
        | "link"
        | "image"
        | "table"
        | "header"
        | "row"
        | "cell"
        | "column"
        | "raw";
      children?: Part[];
      label?: string;
      level?: number;
      checked?: boolean;
      align?: "left" | "center" | "right";
    };
export type Block = {
  line: number;
  content: Part;
};
export type Parsed = {
  id: number;
  blocks: Block[];
  issue?: string;
};
export type PendingText = { id: number; text: string };
export const tooLarge = "This document is too large to preview. The source is still editable.";

/** Interpolate between block boundaries, keeping both ends reachable even when
 * a long code fence or table differs greatly in height from the source. */
export function scrollBetween(at: number, from: number[], to: number[]) {
  if (from.length < 2 || from.length !== to.length || at <= 0) return 0;
  let high = from.length - 1;
  if (at >= from[high]) return to[high];
  let low = 0;
  while (high - low > 1) {
    const mid = (high + low) >> 1;
    if (from[mid] <= at) low = mid;
    else high = mid;
  }
  const distance = from[high] - from[low];
  if (distance <= 0) return to[low];
  return to[low] + ((to[high] - to[low]) * (at - from[low])) / distance;
}
