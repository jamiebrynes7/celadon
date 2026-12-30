import type { HomeInfo } from '../api.ts';
import { onLook } from '../look.ts';

/** How often an open page asks for news, and how soon again after a failure or while a ticket is late. */
const NEWS = 60_000, RETRY = 5000;

type Options = {
  /** Whether home is on screen and may change. */
  isOpen(): boolean;
  /** Asks the server for home. Resolves to undefined if the answer is out of date. */
  fetch(): Promise<HomeInfo | undefined>;
  show(info: HomeInfo): void | Promise<void>;
  fail(): void;
  /** Called every second with the time until the next ticket. */
  tick(ms: number): void;
};

/** Keeps home up to date: when it is opened, every minute, when the next ticket comes, and when the page is looked at again. */
export class Visits {
  private options: Options;
  private latest = 0;
  private retry?: ReturnType<typeof setTimeout>;
  /** When the next ticket comes, by this device's clock. */
  private nextTicketAt = Infinity;
  private askedAt = 0;

  constructor(options: Options) {
    this.options = options;
    onLook(() => void this.refresh());
    setInterval(() => this.tick(), 1000);
  }

  async refresh() {
    const { options } = this, turn = ++this.latest;
    clearTimeout(this.retry);
    if (!options.isOpen()) return;
    this.askedAt = Date.now();
    try {
      const info = await options.fetch();
      if (!info || turn !== this.latest) return;
      this.nextTicketAt = Date.now() + info.nextTicketAt - info.now;
      this.tick();
      if (options.isOpen()) await options.show(info);
    } catch (error) {
      console.error(error);
      if (turn !== this.latest) return;
      this.retry = setTimeout(() => void this.refresh(), RETRY);
      if (options.isOpen()) options.fail();
    }
  }

  private tick() {
    const left = this.nextTicketAt - Date.now();
    if (left === Infinity) return;
    this.options.tick(left);
    // Asking a moment later makes sure that the server's day has turned too.
    const isLate = left <= -500, since = Date.now() - this.askedAt;
    if (since < (isLate ? RETRY : NEWS) || !isLate && document.visibilityState !== 'visible') return;
    if (this.options.isOpen()) void this.refresh();
  }
}
