import type { Documents } from "./documents.ts";
import { button, byId, message, textOf } from "./picker.ts";
import type {
  ChangeGroup,
  GitEntry,
  GitState,
  Host,
  ProjectMatch,
  SearchQuery,
  SearchResult,
} from "./protocol.ts";

type Mode = "search" | "git";
type Item = { node: HTMLButtonElement; target: ProjectMatch | GitEntry };
const groups: [ChangeGroup, string][] = [
  ["conflict", "Conflicts"],
  ["staged", "Staged"],
  ["working", "Working tree"],
  ["untracked", "Untracked"],
];

function element<K extends keyof HTMLElementTagNameMap>(tag: K, text = "", className = "") {
  const node = document.createElement(tag);
  if (text) node.textContent = text;
  if (className) node.className = className;
  return node;
}
function count(n: number, one: string, many = one + "s") {
  return n.toLocaleString() + " " + (n === 1 ? one : many);
}

export function projectTools(host: Host, documents: Documents) {
  const drawer = byId("project-drawer");
  const field = byId<HTMLInputElement>("project-query");
  const filters = byId("file-filters");
  const include = byId<HTMLInputElement>("include");
  const exclude = byId<HTMLInputElement>("exclude");
  const summary = byId("project-summary");
  const results = byId("project-results");
  const compact = () => matchMedia("(max-width: 694px)").matches;
  let mode: Mode = "search";
  let delayed = 0,
    ticket = 0,
    chosen = -1;
  let pending: "search" | "git" | "diff" | null = null;
  let entries: Item[] = [];
  let lastQuery = "";

  function notice(note: string, error = false) {
    summary.textContent = note;
    summary.classList.toggle("error", error);
  }
  function working(value: typeof pending) {
    pending = value;
    results.setAttribute("aria-busy", String(!!value));
    button("stop-search").hidden = value !== "search";
    button("refresh-project").hidden = value === "search";
    button("refresh-project").disabled = !!value;
  }
  function cancel() {
    clearTimeout(delayed);
    delayed = 0;
    ticket++;
    if (pending === "search") void host.request("search-cancel", {}).catch(() => {});
    working(null);
  }
  function clear() {
    entries = [];
    chosen = -1;
    results.replaceChildren();
    results.removeAttribute("aria-activedescendant");
    field.removeAttribute("aria-activedescendant");
    button("previous-hit").disabled = button("next-hit").disabled = true;
  }
  function highlight(index: number, reveal = true) {
    if (!entries.length || pending === "diff") return;
    entries[chosen]?.node.setAttribute("aria-selected", "false");
    chosen = (index + entries.length) % entries.length;
    const item = entries[chosen];
    item.node.setAttribute("aria-selected", "true");
    results.setAttribute("aria-activedescendant", item.node.id);
    field.setAttribute("aria-activedescendant", item.node.id);
    if (reveal) item.node.scrollIntoView({ block: "nearest" });
  }
  function hiliteButtons() {
    button("git-changes").setAttribute("aria-pressed", String(!drawer.hidden && mode === "git"));
    button("project-search").setAttribute("aria-pressed", String(!drawer.hidden && mode === "search"));
  }
  function close(focus = true) {
    cancel();
    drawer.hidden = true;
    hiliteButtons();
    if (focus) documents.focus();
  }
  async function compare(item: GitEntry) {
    const before = documents.active;
    const request = ++ticket;
    working("diff");
    try {
      const data = await host.request("git-diff", { relative: item.relative, group: item.group });
      if (request !== ticket || before !== documents.active) return;
      if (compact()) close(false);
      documents.inspect(item.relative, data);
    } catch (error) {
      if (request === ticket) message(textOf(error), 5000);
    } finally {
      if (request === ticket) working(null);
    }
  }
  function openEntry(index: number) {
    const target = entries[index]?.target;
    if (!target || pending) return;
    highlight(index);
    if ("parts" in target) {
      if (compact()) close(false);
      void documents.jump(target.relative, target);
    } else void compare(target);
  }
  function row(target: Item["target"]) {
    const index = entries.length;
    const node = element("button");
    entries.push({ node, target });
    node.type = "button";
    node.tabIndex = -1;
    node.id = "entry-" + index;
    node.className = "result";
    node.dataset.relative = target.relative;
    node.setAttribute("role", "option");
    node.setAttribute("aria-selected", "false");
    node.onclick = () => openEntry(index);
    return node;
  }
  function showSearch(data: SearchResult) {
    const fragment = document.createDocumentFragment();
    let path = "";
    let files = 0;
    for (const hit of data.matches) {
      if (hit.relative !== path) {
        path = hit.relative;
        files++;
        const heading = element("div", path, "result-heading path");
        heading.title = path;
        fragment.append(heading);
      }
      const node = row(hit);
      node.title = hit.relative + ":" + hit.line + ":" + hit.column + "\n" + hit.parts.join("");
      const number = element("span", String(hit.line), "line-number");
      const context = element("code");
      const match = element("mark", hit.parts[1] || "▏");
      context.append(
        element("span", hit.parts[0], "prefix"),
        match,
        element("span", hit.parts[2], "suffix"),
      );
      node.append(number, context);
      fragment.append(node);
    }
    const total = data.matches.length;
    let phrase = total
      ? count(total, "match", "matches") + " in " + count(files, "file")
      : "No matches";
    if (data.limited) phrase = "Partial results · " + phrase;
    const scanned =
      count(data.scanned, "saved file") +
      " searched" +
      (data.skipped ? " · " + data.skipped + " skipped" : "");
    notice(total ? phrase : phrase + " · " + scanned);
    if (total) fragment.append(element("p", scanned, "scanned-count"));
    if (data.limited)
      fragment.append(
        element("p", "Narrow the query or add a file filter for more results.", "scanned-count"),
      );
    results.append(fragment);
    button("previous-hit").disabled = button("next-hit").disabled = !total;
    highlight(0, false);
  }
  function pressed(id: string) {
    return button(id).getAttribute("aria-pressed") === "true";
  }
  function argumentsForSearch(): SearchQuery {
    return {
      query: field.value,
      matchCase: pressed("case-sensitive"),
      regex: pressed("use-regex"),
      wholeWord: pressed("whole-word"),
      include: include.value.trim(),
      exclude: exclude.value.trim(),
    };
  }
  function changed(now = false) {
    cancel();
    clear();
    button("filters").classList.toggle("applied", !!(include.value.trim() || exclude.value.trim()));
    const params = argumentsForSearch();
    lastQuery = JSON.stringify(params);
    if (!params.query) {
      notice("Search saved text in this work corner.");
      return;
    }
    notice("Searching…");
    const request = ticket;
    async function run() {
      delayed = 0;
      working("search");
      try {
        const data = await host.request("search", params);
        if (request === ticket) showSearch(data);
      } catch (error) {
        if (request === ticket) notice(textOf(error), true);
      } finally {
        if (request === ticket) working(null);
      }
    }
    if (now) void run();
    else delayed = window.setTimeout(run, 275);
  }
  function showGit(data: GitState) {
    const fragment = document.createDocumentFragment();
    byId("branch-name").textContent = data.branch;
    byId("branch-name").title = data.branch;
    byId("branch").hidden = false;
    for (const [id, title] of groups) {
      const items = data.entries.filter((entry) => entry.group === id);
      if (!items.length) continue;
      const header = element("div", title, "result-heading");
      header.append(element("span", String(items.length), "group-count"));
      fragment.append(header);
      for (const entry of items) {
        const node = row(entry);
        node.dataset.group = entry.group;
        const parts = entry.relative.split("/");
        const file = parts.pop()!;
        const line = element("span", "", "change-title");
        const details = entry.previous ? "From " + entry.previous : parts.join("/");
        line.append(element("strong", file));
        if (details) line.append(element("small", details));
        const badge = element("span", entry.label, "change-label");
        badge.dataset.change = entry.label;
        node.title = entry.relative + " · " + entry.label + (details ? "\n" + details : "");
        node.append(line, badge);
        fragment.append(node);
      }
    }
    results.append(fragment);
    const n = entries.length;
    notice(n ? (data.limited ? "First " : "") + count(n, "saved change") : "Working tree is clean.");
    highlight(0, false);
  }
  async function git() {
    cancel();
    clear();
    const request = ticket;
    working("git");
    notice("Reading local changes…");
    byId("branch").hidden = true;
    try {
      const data = await host.request("git-status", {});
      if (request === ticket) showGit(data);
    } catch (error) {
      if (request === ticket) notice(textOf(error), true);
    } finally {
      if (request === ticket) working(null);
    }
  }
  function show(next: Mode, selection = "") {
    mode = next;
    drawer.hidden = false;
    hiliteButtons();
    const find = mode === "search";
    byId("drawer-title").textContent = find ? "Find in project" : "Git changes";
    byId("search-tools").hidden = !find;
    byId("drawer-foot").hidden = !find;
    button("filters").hidden = !find;
    byId("branch").hidden = true;
    if (find) {
      if (selection && selection !== field.value) {
        field.value = selection;
        button("use-regex").setAttribute("aria-pressed", "false");
      }
      changed(true);
      field.focus();
      field.select();
    } else {
      void git();
      results.focus();
    }
  }
  function nextHit(direction: number) {
    if (mode !== "search" || !entries.length || pending) return;
    openEntry((chosen + direction + entries.length) % entries.length);
  }

  for (const id of ["case-sensitive", "use-regex", "whole-word"]) {
    button(id).onclick = () => {
      button(id).setAttribute("aria-pressed", String(!pressed(id)));
      field.focus();
      changed(true);
    };
  }
  button("filters").onclick = () => {
    filters.hidden = !filters.hidden;
    button("filters").setAttribute("aria-expanded", String(!filters.hidden));
    (filters.hidden ? field : include).focus();
  };
  button("refresh-project").onclick = () => (mode === "search" ? changed(true) : void git());
  button("stop-search").onclick = () => {
    cancel();
    notice("Search stopped.");
    field.focus();
  };
  button("previous-hit").onclick = () => nextHit(-1);
  button("next-hit").onclick = () => nextHit(1);
  button("drawer-close").onclick = () => close();
  for (const input of [field, include, exclude]) {
    input.oninput = (e) => {
      if (!(e as InputEvent).isComposing) changed();
    };
    input.addEventListener("compositionend", () => changed());
  }
  drawer.onkeydown = (e) => {
    if (e.isComposing) return;
    if (e.key === "Escape") {
      close();
    } else if (e.altKey && !e.ctrlKey && mode === "search" && /^[crw]$/i.test(e.key)) {
      const toggle =
        e.key.toLowerCase() === "c"
          ? "case-sensitive"
          : e.key.toLowerCase() === "w"
            ? "whole-word"
            : "use-regex";
      button(toggle).click();
    } else if (e.target instanceof HTMLButtonElement) return;
    else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      highlight(chosen + (e.key === "ArrowDown" ? 1 : -1));
    } else if (e.key === "Enter") {
      if (
        mode === "search" &&
        (delayed || lastQuery !== JSON.stringify(argumentsForSearch()) || (!entries.length && !pending))
      )
        changed(true);
      else openEntry(chosen);
    } else return;
    e.preventDefault();
    e.stopPropagation();
  };
  return {
    show,
    close,
    saved() {
      if (!drawer.hidden && mode === "git" && !pending && !documents.reviewPath) void git();
    },
    narrowSelection() {
      if (!drawer.hidden && compact()) close(false);
    },
    visible: () => !drawer.hidden,
    mode: () => mode,
    focused: () => drawer.contains(document.activeElement),
    nextHit,
    toggle(next: Mode, selection = "") {
      if (!drawer.hidden && mode === next) close();
      else show(next, selection);
    },
  };
}
