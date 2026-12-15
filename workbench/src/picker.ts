import { rank } from "./core.ts";

export function byId<T extends HTMLElement = HTMLElement>(id: string) {
  return document.getElementById(id) as T;
}
export function button(id: string) {
  return byId<HTMLButtonElement>(id);
}
export function textOf(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

let toastTimer = 0;
export function message(text: string, delay = 3100) {
  const toast = byId("toast");
  clearTimeout(toastTimer);
  toast.textContent = text;
  toast.hidden = false;
  toastTimer = window.setTimeout(() => (toast.hidden = true), delay);
}

for (const popup of document.querySelectorAll("dialog")) {
  popup.addEventListener("click", (e) => {
    if (e.target !== popup) return;
    const r = popup.getBoundingClientRect();
    if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) {
      popup.close("cancel");
    }
  });
}

export function confirmChoice(title: string, body: string, positive: string, discard?: string) {
  const modal = byId<HTMLDialogElement>("confirm");
  byId("confirm-title").textContent = title;
  byId("confirm-body").textContent = body;
  const yes = button("positive");
  yes.textContent = positive;
  yes.onclick = () => modal.close("positive");
  button("discard").hidden = !discard;
  button("discard").textContent = discard ?? "";
  button("discard").onclick = () => modal.close("discard");
  button("cancel").onclick = () => modal.close("cancel");
  modal.returnValue = "cancel";
  modal.showModal();
  return new Promise<string>((resolve) => {
    modal.addEventListener("close", () => resolve(modal.returnValue), { once: true });
  });
}

export type Row = {
  name: string;
  label?: string;
  detail?: string;
  shortcut?: string;
  hit?: [string, string, string];
};
type Choices = { items: Row[]; note?: string };
type PickerOptions<T> = {
  title: string;
  hint: string;
  value?: string;
  source?: () => Promise<Choices>;
  search?: (query: string) => Choices;
  filter?: (query: string) => string;
  accept?: string;
  note?: string;
  describe?: (input: string) => string;
  validate: (text: string) => T;
  closeRow?: (text: string) => T;
  beside?: (text: string) => T;
};

export function select<T>(options: PickerOptions<T>): Promise<T | null> {
  const picker = byId<HTMLDialogElement>("picker");
  const input = byId<HTMLInputElement>("query");
  const choices = byId("choices");
  const footer = byId("picker-note");
  const accept = button("accept");
  byId("picker-title").textContent = options.title;
  input.value = options.value ?? "";
  input.placeholder = options.hint;
  const list = !!(options.source || options.search);
  input.setAttribute("aria-expanded", String(list));
  input.removeAttribute("aria-activedescendant");
  choices.replaceChildren();
  accept.hidden = !options.accept;
  accept.textContent = options.accept ?? "Open";
  let current = 0,
    live = true;
  let all = new Map<string, Row>();
  let result: T | null = null;
  let visible: string[] = [];
  let names: string[] = [];
  let note = options.note ?? "";
  let loading = !!options.source;
  let frame = 0;

  function status(text: string, error = false) {
    footer.textContent = text;
    footer.classList.toggle("error", error);
  }
  function highlight(next: number) {
    if (!visible.length) return;
    choices.children[current]?.setAttribute("aria-selected", "false");
    current = (next + visible.length) % visible.length;
    const active = choices.children[current] as HTMLElement;
    active.setAttribute("aria-selected", "true");
    input.setAttribute("aria-activedescendant", active.id);
    active.scrollIntoView({ block: "nearest" });
  }
  function rowsFrom(data: Choices) {
    all = new Map(data.items.map((row) => [row.name, row]));
    names = [...all.keys()];
    note = data.note ?? note;
  }
  function refresh() {
    cancelAnimationFrame(frame);
    frame = 0;
    current = 0;
    if (loading || !list) return;
    if (options.search) rowsFrom(options.search(input.value));
    visible = options.search ? names : rank(names, options.filter?.(input.value) ?? input.value);
    choices.replaceChildren();
    input.removeAttribute("aria-activedescendant");
    const rows = document.createDocumentFragment();
    for (const [index, name] of visible.entries()) {
      const option = all.get(name)!;
      const el = document.createElement("div");
      el.className = "choice";
      el.id = "choice-" + index;
      el.setAttribute("role", "option");
      el.setAttribute("aria-selected", "false");
      el.title = option.hit ? (option.detail ?? "") : name;
      const title = document.createElement("b");
      if (option.hit) {
        el.classList.add("hit");
        const mark = document.createElement("mark");
        mark.textContent = option.hit[1];
        title.append(option.hit[0], mark, option.hit[2]);
      } else title.textContent = option.label ?? name;
      el.append(title);
      if (option.detail) {
        const detail = document.createElement("small");
        detail.textContent = option.detail;
        el.append(detail);
      }
      if (option.shortcut) {
        const key = document.createElement("kbd");
        key.textContent = option.shortcut;
        el.append(key);
      }
      if (options.closeRow) {
        const close = document.createElement("button");
        close.type = "button";
        close.className = "close-choice";
        close.textContent = "×";
        close.title = "Close tab (Ctrl+W)";
        close.setAttribute("aria-label", "Close " + (option.label ?? name));
        close.tabIndex = -1;
        close.onclick = (event) => {
          event.stopPropagation();
          current = index;
          submit("close");
        };
        el.append(close);
      }
      el.onmousedown = (e) => e.preventDefault();
      el.onclick = (event) => {
        current = index;
        submit(event.altKey ? "beside" : "default");
      };
      rows.append(el);
    }
    choices.append(rows);
    status(
      visible.length
        ? note || "↑ ↓ to choose · Enter to open"
        : note && !names.length
          ? note
          : "No matches",
    );
    highlight(0);
  }
  function submit(mode: "default" | "close" | "beside" = "default") {
    if (frame) refresh();
    const value = list ? visible[current] : input.value;
    if (value === undefined || loading) return;
    try {
      const act = mode === "close" ? options.closeRow : mode === "beside" ? options.beside : undefined;
      result = (act ?? options.validate)(value);
      picker.close();
    } catch (error) {
      status(textOf(error), true);
    }
  }
  accept.onclick = () => submit();
  input.oninput = () => {
    if (!list) return status(options.describe?.(input.value) ?? note);
    if (!frame) frame = requestAnimationFrame(refresh);
  };
  input.onkeydown = (e) => {
    if (e.isComposing) return;
    if (frame) refresh();
    if (
      options.closeRow &&
      (e.ctrlKey || e.metaKey) &&
      !e.shiftKey &&
      !e.altKey &&
      e.key.toLowerCase() === "w"
    ) {
      e.preventDefault();
      if (!e.repeat) submit("close");
    } else if (e.key === "Enter") {
      e.preventDefault();
      submit(e.ctrlKey || e.metaKey ? "beside" : "default");
    } else if (["ArrowDown", "ArrowUp"].includes(e.key) && visible.length) {
      e.preventDefault();
      highlight(current + (e.key === "ArrowDown" ? 1 : -1));
    }
  };
  status(loading ? "Loading…" : (options.describe?.(input.value) ?? note));
  picker.showModal();
  input.focus();
  input.select();
  if (options.search) refresh();
  if (options.source) {
    options
      .source()
      .then((data) => {
        if (!live) return;
        rowsFrom(data);
        loading = false;
        refresh();
      })
      .catch((error) => {
        if (live) status(textOf(error), true);
      });
  }
  return new Promise((resolve) => {
    picker.addEventListener(
      "close",
      () => {
        live = false;
        cancelAnimationFrame(frame);
        resolve(result);
      },
      { once: true },
    );
  });
}

export function choose(title: string, items: Row[]) {
  return select({
    title,
    hint: "Type to filter",
    source: async () => ({ items }),
    validate: (value) => value,
  });
}
