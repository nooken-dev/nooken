import type { editor as ed } from "monaco-editor";
import type { Documents, Tab } from "./documents.ts";
import { MAX_SOURCE, scrollBetween, tooLarge, type Parsed, type Part } from "./markdown.ts";
import { button, byId, select } from "./picker.ts";
import { matchPreview } from "./core.ts";
import { webAddress, ctrlReview, type Review } from "./links.ts";

// Map a fixed vocabulary to HTML elements. Source text only becomes text nodes.
// No URL-bearing elements, raw markup, event attributes or author CSS.
export function renderPart(part: Part, review?: Review): Node {
  if (typeof part === "string") return document.createTextNode(part);
  let node: HTMLElement;
  switch (part.kind) {
    case "paragraph":
      node = document.createElement("p");
      break;
    case "heading": {
      const tag = (["h1", "h2", "h3", "h4", "h5", "h6"] as const)[(part.level ?? 1) - 1] ?? "h2";
      node = document.createElement(tag);
      break;
    }
    case "rule":
      return document.createElement("hr");
    case "break":
      return document.createElement("br");
    case "quote":
      node = document.createElement("blockquote");
      break;
    case "list":
      node = document.createElement("ul");
      break;
    case "ordered": {
      const list = document.createElement("ol");
      if (part.level !== undefined && Number.isInteger(part.level)) list.start = part.level;
      node = list;
      break;
    }
    case "item":
      node = document.createElement("li");
      if (part.checked !== undefined) {
        node.className = part.checked ? "task done" : "task";
        const mark = document.createElement("span");
        mark.className = "tick";
        mark.textContent = part.checked ? "✓" : "";
        mark.setAttribute("role", "img");
        mark.setAttribute("aria-label", part.checked ? "Complete" : "Incomplete");
        node.append(mark);
      }
      break;
    case "strong":
      node = document.createElement("strong");
      break;
    case "em":
      node = document.createElement("em");
      break;
    case "strike":
      node = document.createElement("del");
      break;
    case "code":
      node = document.createElement("code");
      break;
    case "fence":
    case "raw": {
      const box = document.createElement("pre");
      const code = document.createElement("code");
      code.textContent = typeof part.children?.[0] === "string" ? part.children[0] : "";
      if (part.label) {
        const tag = document.createElement("small");
        tag.textContent = part.label;
        box.append(tag);
      }
      box.append(code);
      return box;
    }
    case "link": {
      node = document.createElement("span");
      node.className = "reference";
      const url = webAddress(part.label ?? "");
      if (url && review) {
        node.classList.add("reviewable");
        node.title = "Ctrl-click to review " + url;
        node.addEventListener("click", (event) => ctrlReview(event, () => review(url, "Markdown")));
      } else {
        node.title = "Reference · " + (part.label ?? "").slice(0, 360);
      }
      break;
    }
    case "image":
      node = document.createElement("span");
      node.className = "image-alt";
      node.title = "Only the image description is shown";
      break;
    case "table":
      node = document.createElement("table");
      break;
    case "header":
    case "row":
      node = document.createElement("tr");
      break;
    case "column":
    case "cell":
      node = part.kind === "column" ? document.createElement("th") : document.createElement("td");
      if (part.align === "right" || part.align === "center") node.className = part.align;
      break;
    default:
      return document.createTextNode("");
  }
  for (const child of part.children ?? []) node.append(renderPart(child, review));
  return node;
}

const deadline = 2100;

export function reading(
  documents: Documents,
  persist: () => void,
  modeChanged: () => void,
  review: Review,
) {
  const view = byId("reader");
  const article = byId("reading-page");
  const editor = documents.left.editor;
  let follow = true;
  let expanded = false;
  let target: Tab | null = null;
  let model: ed.ITextModel | null = null;
  let subscription: { dispose(): void } | undefined;
  let worker: Worker | undefined;
  let version = 0;
  let timer = 0;
  let timeout = 0;
  let pending = false;
  let initialTop: number | undefined;
  let blocks: { line: number; node: HTMLElement }[] = [];
  let headings: { line: number; label: string; node: HTMLElement }[] = [];
  let offsets: { source: number[]; page: number[] } | undefined;
  let sourceTarget = -1,
    pageTarget = -1;
  let frame = 0;

  const paired = () => !!model && documents.left.tab === target;
  const linked = () => follow && paired() && !pending && !expanded && !documents.comparing;
  const top = () => initialTop ?? view.scrollTop;

  function stop() {
    clearTimeout(timer);
    clearTimeout(timeout);
    timeout = 0;
    worker?.terminate();
    worker = undefined;
  }

  // Position pairs depend on both Monaco's wrapped lines and DOM block sizes.
  // Rebuild only when the text, scale or pane geometry changes.
  function anchors() {
    if (offsets) return offsets;
    const sourceHeight = Math.max(0, editor.getScrollHeight() - editor.getLayoutInfo().height);
    const pageHeight = Math.max(0, view.scrollHeight - view.clientHeight);
    const source = [0],
      page = [0];
    for (const block of blocks) {
      const s = editor.getTopForLineNumber(block.line);
      const p = block.node.offsetTop;
      if (s >= sourceHeight || p >= pageHeight) break;
      if (s > source.at(-1)! && p > page.at(-1)!) {
        source.push(s);
        page.push(p);
      }
    }
    source.push(sourceHeight);
    page.push(pageHeight);
    offsets = { source, page };
    return offsets;
  }

  function toPreview() {
    if (!linked()) return;
    const { source, page } = anchors();
    if (source.at(-1)! <= 0) return;
    pageTarget = Math.round(scrollBetween(editor.getScrollTop(), source, page));
    view.scrollTop = pageTarget;
  }
  function toEditor() {
    if (!linked()) return;
    const { source, page } = anchors();
    if (page.at(-1)! <= 0) return;
    sourceTarget = Math.round(scrollBetween(view.scrollTop, page, source));
    editor.setScrollTop(sourceTarget);
  }
  function queue(action: () => void) {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(action);
  }
  function reflow() {
    offsets = undefined;
    if (target && linked()) queue(toPreview);
  }
  editor.onDidLayoutChange(reflow);
  editor.onDidContentSizeChange(reflow);
  editor.onDidScrollChange((event) => {
    if (!event.scrollTopChanged || !linked()) return;
    if (Math.abs(event.scrollTop - sourceTarget) > 1) queue(toPreview);
    sourceTarget = -1;
  });
  view.addEventListener(
    "scroll",
    () => {
      if (!target || initialTop !== undefined) return;
      persist();
      if (linked() && Math.abs(view.scrollTop - pageTarget) > 1) queue(toEditor);
      pageTarget = -1;
    },
    { passive: true },
  );

  function zoom(value: boolean) {
    if (value === expanded || (value && !target)) return;
    // Keep the paragraph at the top in sight when text reflows.
    const at = view.scrollTop;
    let anchor: HTMLElement | undefined;
    for (const block of blocks) {
      if (block.node.offsetTop > at + 12) break;
      anchor = block.node;
    }
    const delta = anchor ? at - anchor.offsetTop : 0;
    expanded = value;
    queueMicrotask(modeChanged);
    byId("panes").classList.toggle("reading-full", value);
    const control = button("md-full");
    control.title = value ? "Restore split view (Esc)" : "Expand reading area (Alt+Shift+M)";
    control.setAttribute("aria-pressed", String(value));
    button("md-follow").disabled = value || !paired();
    offsets = undefined;
    pageTarget = anchor ? anchor.offsetTop + delta : at;
    view.scrollTop = pageTarget;
    if (value) view.focus({ preventScroll: true });
    else if (linked()) queue(toEditor);
  }
  function toggle() {
    if (target) zoom(!expanded);
  }
  button("md-full").onclick = toggle;
  byId("left-pane").addEventListener("focusin", () => zoom(false));

  function edit(line?: number) {
    if (!target) return;
    zoom(false);
    documents.activate(target);
    if (line && editor.getModel()) {
      const position = editor.getModel()!.validatePosition({ lineNumber: line, column: 1 });
      editor.setPosition(position);
      editor.revealPositionInCenterIfOutsideViewport(position);
    }
    reflow();
  }
  view.addEventListener("dblclick", (event) => {
    if (event.ctrlKey) return;
    if (event.target instanceof Element) {
      const block = event.target.closest<HTMLElement>("[data-line]");
      if (block) edit(Number(block.dataset.line));
    }
  });

  async function find() {
    if (!target) return;
    const available = blocks.map(({ line, node }) => ({ line, node, text: node.textContent ?? "" }));
    const chosen = await select({
      title: "Find in preview",
      hint: "Search rendered text",
      search(query) {
        const items = [];
        const needle = query.toLowerCase();
        if (needle) {
          for (let i = 0; i < available.length && items.length < 80; i++) {
            const { line, text } = available[i];
            const start = text.toLowerCase().indexOf(needle);
            if (start < 0) continue;
            items.push({
              name: String(i),
              detail: "Source line " + line,
              hit: matchPreview(text, start + 1, start + query.length + 1),
            });
          }
        }
        return {
          items,
          note: items.length
            ? "Enter to show the passage"
            : query
              ? "No matching passage"
              : "Search headings, paragraphs and code",
        };
      },
      validate: (key) => available[Number(key)],
    });
    if (chosen?.node.isConnected) {
      view.scrollTop = Math.max(0, chosen.node.offsetTop - 24);
      chosen.node.classList.add("reading-match");
      window.setTimeout(() => chosen.node.classList.remove("reading-match"), 1800);
    }
    if (target) view.focus({ preventScroll: true });
  }

  async function outline() {
    const available = headings;
    if (!available.length) return;
    const section = await select({
      title: "Document headings",
      hint: "Jump to a section",
      source: async () => ({
        items: available.map((item) => ({
          name: item.label + " · " + item.line,
          label: item.label,
          detail: "Line " + item.line,
        })),
      }),
      validate: (key) => available.find((item) => item.label + " · " + item.line === key),
    });
    if (section && section.node.isConnected) {
      view.focus({ preventScroll: true });
      view.scrollTop = section.node.offsetTop - 16;
    } else if (target) view.focus({ preventScroll: true });
  }

  function setFollow(on: boolean) {
    follow = on;
    button("md-follow").setAttribute("aria-pressed", String(follow));
    reflow();
  }
  button("md-headings").onclick = () => void outline();
  button("md-source").onclick = () => edit();
  button("md-follow").onclick = () => {
    setFollow(!follow);
    persist();
  };

  function empty(note: string) {
    blocks = [];
    headings = [];
    offsets = undefined;
    button("md-headings").disabled = true;
    article.replaceChildren();
    if (!note) return;
    const message = document.createElement("p");
    message.className = "reading-empty";
    message.textContent = note;
    article.append(message);
  }

  function render(data: Parsed) {
    if (data.id !== version || !target) return;
    clearTimeout(timeout);
    pending = false;
    view.removeAttribute("aria-busy");
    offsets = undefined;
    if (!data.blocks.length) {
      empty(data.issue ?? "Start writing to see your preview.");
      initialTop = undefined;
      return;
    }
    const body = document.createDocumentFragment();
    blocks = [];
    headings = [];
    for (const { line, content } of data.blocks) {
      const rendered = renderPart(content, review);
      const node = rendered instanceof HTMLElement ? rendered : document.createElement("p");
      if (rendered !== node) node.append(rendered);
      node.dataset.line = String(line);
      if (typeof content !== "string" && content.kind === "heading") {
        headings.push({ line, node, label: node.textContent?.slice(0, 180) || "Section" });
      }
      blocks.push({ line, node });
      body.append(node);
    }
    const position = top();
    const restore = initialTop !== undefined;
    article.replaceChildren(body);
    button("md-headings").disabled = !headings.length;
    initialTop = undefined;
    pageTarget = position;
    view.scrollTop = position;
    if (!restore && linked()) queue(toPreview);
  }

  function failed(id: number) {
    if (id !== version) return;
    stop();
    render({ id, blocks: [], issue: "Could not finish the preview. You can keep editing the source." });
  }

  function request(delay = 0) {
    clearTimeout(timer);
    const id = ++version;
    pending = true;
    view.setAttribute("aria-busy", "true");
    timer = window.setTimeout(() => {
      if (!model || model.isDisposed() || id !== version) return;
      if (model.getValueLength() > MAX_SOURCE) {
        stop();
        return render({ id, blocks: [], issue: tooLarge });
      }
      // Cancel a slow previous parse. A single stalled document must never
      // trap future requests or block editing and saves on the main thread.
      if (timeout) stop();
      if (!worker) {
        try {
          worker = new Worker("./markdown.worker.js", { name: "Puffin Bay Markdown" });
        } catch {
          failed(id);
          return;
        }
        worker.onmessage = (event: MessageEvent<Parsed>) => {
          if (event.data.id !== version) return;
          clearTimeout(timeout);
          timeout = 0;
          render(event.data);
        };
        const parser = worker;
        worker.onerror = () => {
          if (parser === worker) failed(version);
        };
      }
      timeout = window.setTimeout(() => failed(id), deadline);
      worker.postMessage({ id, text: model.getValue() });
    }, delay);
  }

  function update() {
    const tab = documents.preview;
    if (tab !== target || documents.comparing) zoom(false);
    const next = tab?.model ?? null;
    const source = !!next && tab === documents.left.tab;
    button("md-follow").disabled = !source || expanded;
    button("md-follow").title = source
      ? "Sync scrolling with source"
      : "Edit this document to sync scrolling";
    if (target === tab && model === next) {
      if (tab && !model && tab.issue) empty(tab.issue);
      return;
    }
    ++version;
    stop();
    timeout = 0;
    subscription?.dispose();
    if (tab !== target) {
      if (target) initialTop = undefined;
      view.scrollTop = 0;
      empty(tab ? "Opening preview…" : "");
    }
    target = tab;
    model = next;
    pending = false;
    if (!model) {
      if (tab?.issue) empty(tab.issue);
      return;
    }
    subscription = model.onDidChangeContent(() => request(130));
    request();
  }

  return {
    update,
    reflow,
    top,
    toggle,
    zoom,
    find,
    edit,
    expanded: () => expanded,
    follow: () => follow,
    restore(synced: boolean, at: number) {
      setFollow(synced);
      initialTop = at;
    },
  };
}
