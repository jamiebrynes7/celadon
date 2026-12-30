/** How often it looks for a quiet moment, how long that has to have lasted, and how soon it asks again after a failure. */
const TICK = 1000, QUIET = 5000, RETRY = 5000;
const KEY = 'updated';

type Options = {
  /** The build that this page runs. Without one, as from Vite's own server, nothing is ever reloaded. */
  build: string | undefined;
  /** Asks the server for the page as it is now. */
  ask(): Promise<string>;
  isVisible(): boolean;
  /** Whether a reload would interrupt or lose nothing right now. */
  isQuiet(): boolean;
  /** What is kept over a reload. It may throw, and then nothing is ever reloaded. */
  notes(): Pick<Storage, 'getItem' | 'setItem'>;
  /** Rejects if the new page didn't come, and this one goes on. */
  reload(): Promise<never>;
};

/**
 * What tells a build of the page from another: the script and the style that it names, which have a hash of their
 * content. The other scripts count too, as the first one names them. Undefined if this isn't the page.
 */
export function buildOf(html: string): string | undefined {
  const files = [...new Set(html.match(/\/assets\/index-[\w-]{8}\.(?:js|css)\b/g))].sort();
  return ['.js', '.css'].every((type) => files.some((file) => file.endsWith(type))) ? files.join(' ') : undefined;
}

/** Loads a newer build once the page is looked at again, as soon as that disturbs nothing. */
export class Updates {
  private options: Options;
  private isDue = false;
  private isAsking = false;
  private askedAt = -Infinity;
  private busyAt = Date.now();

  constructor(options: Options) {
    this.options = options;
    setInterval(() => {
      this.watch();
      void this.check();
    }, TICK);
  }

  /** The page is looked at again. */
  look() {
    this.isDue = true;
    this.askedAt = -Infinity;
    this.watch();
    void this.check();
  }

  private watch() {
    if (!this.options.isQuiet()) this.busyAt = Date.now();
  }

  private async check() {
    const { build, ask, reload } = this.options;
    if (!build || !this.isDue || this.isAsking || Date.now() - this.askedAt < RETRY || !this.canReload) return;
    this.isDue = false;
    this.isAsking = true;
    this.askedAt = Date.now();
    try {
      const newest = buildOf(await ask());
      if (!newest || newest === build) return;
      // Something began meanwhile. By the time it is over the server may be down, so it is asked again.
      if (!this.canReload) this.isDue = true;
      else if (this.isFirstTry(`${build} > ${newest}`)) {
        await reload().catch((error) => {
          console.warn('reloading failed', error);
          // The new page never came, so whether it helps isn't known yet. The next look tries again.
          this.options.notes().setItem(KEY, '');
        });
      }
    } catch (error) {
      console.warn('looking for a new version failed', error);
      this.isDue = true;
    } finally {
      this.isAsking = false;
    }
  }

  private get canReload() {
    const { isVisible, isQuiet } = this.options;
    return isVisible() && isQuiet() && Date.now() - this.busyAt >= QUIET;
  }

  /** If a reload brought the same old build back, another one wouldn't help. */
  private isFirstTry(step: string) {
    try {
      const notes = this.options.notes();
      if (notes.getItem(KEY) === step) return false;
      notes.setItem(KEY, step);
      return true;
    } catch {
      return false;
    }
  }
}
