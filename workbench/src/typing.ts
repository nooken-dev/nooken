import type { editor, IDisposable } from "monaco-editor";

type TextView = Pick<editor.ICodeEditor, "hasTextFocus" | "onKeyDown">;

// Subscribe only to the current editable Monaco view. Model changes also come
// from disk, undo, recovery and edits by tools, so they are not a sound source.
export function typingSounds(pulse: () => void) {
  let subscribed: TextView | undefined;
  let listener: IDisposable | undefined;
  return (view?: TextView) => {
    if (subscribed === view) return;
    listener?.dispose();
    subscribed = view;
    listener = view?.onKeyDown(({ browserEvent: event, altGraphKey }) => {
      if (
        !event.isTrusted ||
        event.defaultPrevented ||
        event.metaKey ||
        ((event.ctrlKey || event.altKey) && !altGraphKey) ||
        !view.hasTextFocus()
      )
        return;
      // Only test eligibility locally. No event or associated data crosses
      // the boundary. Process/Dead cover composition and accented layouts.
      const key = event.key;
      if (
        key.length === 1 ||
        key === "Enter" ||
        key === "Backspace" ||
        key === "Delete" ||
        key === "Tab" ||
        key === "Process" ||
        key === "Dead"
      )
        pulse();
    });
  };
}
