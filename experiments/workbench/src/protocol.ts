/** A deliberately small, typed message port. The host resolves every locator. */
export type Cursor = { line: number; column: number };
export type FileRef = ({ relative: string } | { asset: string; name: string }) & { cursor?: Cursor };
export type Locator = { relative: string } | { asset: string };
export type Theme = "light" | "dark";
export type Layout = {
  mode: "split" | "markdown";
  left: number;
  right: number;
  focus: 0 | 1;
  ratio: number;
  follow: boolean;
  aLine: number;
  aColumn: number;
  bLine: number;
  bColumn: number;
  aTop: number;
  bTop: number;
};
export type Session = {
  files: FileRef[];
  current: number;
  theme: Theme;
  fontSize: number;
  dirty: boolean;
  wrap?: boolean;
  layout?: Layout;
};
// Buffer text uses the manual quit channel or an explicitly enabled local checkpoint.
// Keeping this out of Session prevents ordinary tab/cursor updates from leaking it.
export type Draft = {
  file: FileRef | null;
  text: string;
  hash: string;
  fresh: boolean;
  cursor: Cursor;
  active: boolean;
};
export type Workspace = Omit<Session, "dirty"> & {
  name: string;
  project: string;
  drafts?: Draft[];
  recovery?: boolean;
};
export type DiskMeta = { name: string; hash: string; bytes: number };
export type DiskFile = DiskMeta & { text: string };
export type Index = { names: string[]; limited: boolean };
export type SearchQuery = {
  query: string;
  matchCase: boolean;
  wholeWord: boolean;
  regex: boolean;
  include: string;
  exclude: string;
};
export type ProjectMatch = Cursor & {
  relative: string;
  hash: string;
  endColumn: number;
  parts: [string, string, string];
};
export type SearchResult = {
  scanned: number;
  skipped: number;
  limited: "" | "time" | "bytes" | "files" | "matches";
  matches: ProjectMatch[];
};
export type ChangeGroup = "working" | "staged" | "conflict" | "untracked";
export type ChangeRef = { relative: string; group: ChangeGroup };
export type GitEntry = ChangeRef & { label: string; previous: string | null };
export type GitState = { branch: string; entries: GitEntry[]; limited: boolean };
export type Comparison = {
  original: string;
  modified: string;
  labels: [string, string];
  openable: boolean;
};
type Empty = Record<string, never>;
type Commands = {
  ready: [Empty, Workspace];
  read: [Locator, DiskFile];
  write: [Locator & { hash: string; text: string; create?: true }, DiskMeta];
  index: [Empty, Index];
  search: [SearchQuery, SearchResult];
  "search-cancel": [Empty, Empty];
  "git-status": [Empty, GitState];
  "git-diff": [ChangeRef, Comparison];
  session: [Session & { query?: number }, Empty];
  drafts: [{ query: number; items: Draft[]; error?: string }, Empty];
  protection: [{ enabled: boolean }, Empty];
  checkpoint: [{ items: Draft[] }, Empty];
  codex: [Partial<Locator> & { selection?: string }, Empty];
  collect: [{ relative: string }, Empty];
  source_pin: [{ relative: string; cursor: Cursor }, Empty];
  browser: [Empty, Empty];
  web_link: [{ url: string; paired: boolean }, Empty];
  chat_dock: [Empty, Empty];
  quick_find: [Empty, Empty];
  go_corner: [{ index: number }, Empty];
  exit: [Empty, Empty];
  terminal: [{ cols: number; rows: number }, Empty];
  input: [{ text: string }, Empty];
  resize: [{ cols: number; rows: number }, Empty];
  terminate: [Empty, Empty];
};
export type Push =
  | { cmd: "open"; file: FileRef }
  | { cmd: "typing"; enabled: boolean }
  | { cmd: "output"; text: string }
  | { cmd: "saved-query"; query?: number }
  | { cmd: "drafts-query"; query: number }
  | { cmd: "focus" | "ended" | "select_for_chat" };
type Reply = { id: number } & ({ ok: true; data: unknown } | { ok: false; error: string });
type Inbound = Reply | Push;
type Waiting = {
  resolve: (value: unknown) => void;
  reject: (error: Error) => void;
  timeout: ReturnType<typeof setTimeout>;
};

declare global {
  interface Window {
    ipc?: { postMessage(text: string): void };
    receive?: (message: Inbound) => void;
  }
}

export class Host {
  private pending = new Map<number, Waiting>();
  private nextId = 1;
  private send: (text: string) => void;
  private push: (event: Push) => void;

  constructor(send: (text: string) => void, onPush: (event: Push) => void) {
    this.send = send;
    this.push = onPush;
  }

  request<T extends keyof Commands>(cmd: T, args: Commands[T][0]): Promise<Commands[T][1]> {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timeout = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error("The work corner did not answer " + cmd + "."));
      }, 30000);
      this.pending.set(id, { resolve: (value) => resolve(value as Commands[T][1]), reject, timeout });
      try {
        this.send(JSON.stringify({ ...args, id, cmd }));
      } catch (error) {
        clearTimeout(timeout);
        this.pending.delete(id);
        reject(error);
      }
    });
  }

  // A transient effect. No request number, timeout, reply or retry.
  typingPulse() {
    try {
      this.send("typing-pulse");
    } catch {
      // Losing the audio surface must never interrupt editing.
    }
  }

  receive(message: Inbound) {
    if (message === null || typeof message !== "object") return;
    if ("id" in message) {
      const waiting = this.pending.get(message.id);
      if (!waiting) return;
      this.pending.delete(message.id);
      clearTimeout(waiting.timeout);
      if (message.ok) waiting.resolve(message.data);
      else waiting.reject(new Error(message.error || "The work corner declined this action."));
    } else {
      this.push(message);
    }
  }
}

export function connect(onPush: (event: Push) => void) {
  const host = new Host((text) => {
    if (!window.ipc) throw new Error("Open this editor from a work corner in Puffin Bay.");
    window.ipc.postMessage(text);
  }, onPush);
  window.receive = (message) => host.receive(message);
  // WebView2 delivers structured JSON directly, including file contents and
  // terminal output. User-controlled text is never evaluated as JavaScript.
  const chrome = (window as Window & { chrome?: { webview?: EventTarget } }).chrome;
  chrome?.webview?.addEventListener("message", (event) => {
    host.receive((event as MessageEvent<Inbound>).data);
  });
  return host;
}
