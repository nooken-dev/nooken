import type { Draft } from "./protocol.ts";

type Track = {
  version(): string | undefined;
  items(): Draft[];
  keep(items: Draft[]): Promise<unknown>;
  report(message: string, warning?: boolean): void;
};

// The caller creates this only after the native opt-in. Idle checks compare
// model versions. Encoding whole buffers on each keystroke would stall typing.
export class Recovery {
  private track: Track;
  private stopped = false;
  private busy = false;
  private kept = "";
  private observed = "";
  private first?: number;
  private last = 0;
  private retry = 0;
  private warned = false;

  constructor(track: Track) {
    this.track = track;
  }

  stop() {
    this.stopped = true;
  }

  async tick(now: number) {
    if (this.busy || this.stopped) return;
    const version = this.track.version();
    // A read or save is in progress. Don't treat it as clean.
    if (version === undefined) return;
    if (!version) {
      if (this.observed) this.track.report("No unsaved edits");
      this.observed = this.kept = "";
      this.first = undefined;
      this.retry = 0;
      this.warned = false;
      return;
    }
    if (version === this.kept) return;
    if (this.observed !== version) {
      this.observed = version;
      this.first ??= now;
      this.last = now;
      this.retry = 0;
    }
    // Wait for a typing break. During long stretches of continuous input
    // refresh the copy at least once every twenty seconds when possible.
    if (now < this.retry || (now - this.last < 3000 && now - (this.first ?? now) < 20000)) return;
    this.busy = true;
    try {
      const items = this.track.items();
      if (!items.length) return;
      await this.track.keep(items);
      if (this.stopped) return;
      this.kept = version;
      this.first = undefined;
      this.warned = false;
      const stamp = new Date().toLocaleTimeString([], {
        hour: "2-digit",
        minute: "2-digit",
        second: "2-digit",
      });
      this.track.report("Last local copy · " + stamp);
    } catch (error) {
      if (this.stopped) return;
      // Back off on persistent failures. A new version gets its own chance.
      this.first = undefined;
      this.retry = now + 30000;
      if (!this.warned) {
        this.warned = true;
        const reason = error instanceof Error ? error.message : "Save your work and retry.";
        this.track.report("Draft recovery delayed. " + reason, true);
      }
    } finally {
      this.busy = false;
    }
  }
}
