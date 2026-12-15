import { button, byId, message, textOf } from "./picker.ts";
import { webAddress, type Review } from "./links.ts";
import type { Host } from "./protocol.ts";

/** The only path from reviewed addresses to the host. Ownership stays with
 * this corner's IPC port. Never open a URL in the editor WebView. */
export function linkReview(host: Host, remember: () => void, refocus: () => void): Review {
  const dialog = byId<HTMLDialogElement>("link-review");
  const address = byId("link-address");
  const site = byId("link-host");
  const beside = button("link-paired");
  let pending = false;
  let selected = "";
  let fromEditor = false;

  async function open(paired: boolean) {
    if (!dialog.open || pending || !selected) return;
    // The address is the canonical value captured for review, never DOM text,
    // an updated selection, a terminal callback argument or a document label.
    const url = selected;
    selected = "";
    pending = true;
    dialog.close();
    try {
      remember();
      await host.request("web_link", { url, paired });
    } catch (error) {
      message(textOf(error), 5000);
    } finally {
      pending = false;
    }
  }

  button("link-cancel").onclick = () => dialog.close();
  beside.onclick = () => void open(true);
  button("link-full").onclick = () => void open(false);
  dialog.onkeydown = (event) => {
    if (event.repeat && event.key === "Enter") event.preventDefault();
  };
  dialog.onclose = () => {
    if (dialog.open) return;
    const cancelled = !!selected;
    selected = "";
    site.textContent = "";
    address.textContent = "";
    if (fromEditor && cancelled) refocus();
  };

  return (input, source) => {
    if (pending || document.querySelector("dialog[open]")) return;
    const canonical = webAddress(input);
    if (!canonical) {
      message("Select one HTTP or HTTPS address, or place the cursor inside it.");
      return;
    }
    selected = canonical;
    fromEditor = source === "Editor";
    byId("link-source").textContent = source;
    site.textContent = new URL(canonical).host;
    address.textContent = canonical;
    address.scrollTop = 0;
    dialog.showModal();
    beside.focus();
  };
}
