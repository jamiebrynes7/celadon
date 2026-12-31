import type { Tab } from './chrome.ts';
import { watchStillness } from './stillness.ts';

export const SIZES = {
  /** An iPhone's screen below the status bar, as in the app on the home screen, with the home bar. */
  iphone: { width: 402, height: 812, scale: 2, isTouch: true, homeBar: 34 },
  desktop: { width: 1280, height: 800, scale: 2, isTouch: false, homeBar: 0 },
} as const;
export type Size = keyof typeof SIZES;

/** How long a state may take to come, and how long nothing may move before a picture, in milliseconds. */
const PATIENCE = 20_000, STILL = 300;
const TICK = 50;

const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));

type Point = { x: number; y: number };

/** What a step may be called, as it is part of a file's name. */
export const STEP = /^[a-z0-9]+(-[a-z0-9]+)*$/;

/** A picture that was taken. step is empty if the scene has only one. */
export type Shot = { step: string; png: Buffer };

/** The game in Chrome, for a scene to play. */
export class Page {
  readonly shots: Shot[] = [];
  /** The browser has no WebGL, so the game is a list. */
  readonly isFlat: boolean;
  private tab: Tab;
  private address: string;
  private size: (typeof SIZES)[Size];
  /** What went wrong on the page, which fails the scene. */
  private errors: string[] = [];
  /** Requests that are under way. */
  private requests = new Set<string>();

  private constructor(tab: Tab, address: string, size: Size, isFlat: boolean) {
    this.tab = tab;
    this.address = address;
    this.size = SIZES[size];
    this.isFlat = isFlat;
    tab.on((method, params) => this.hear(method, params));
  }

  static async open(tab: Tab, address: string, size: Size, isFlat: boolean) {
    const page = new Page(tab, address, size, isFlat), { width, height, scale, isTouch, homeBar } = page.size;
    for (const domain of ['Page', 'Runtime', 'Network', 'Log']) await tab.send(`${domain}.enable`);
    await tab.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile: isTouch });
    await tab.send('Emulation.setSafeAreaInsetsOverride', { insets: { bottom: homeBar } });
    if (isTouch) await tab.send('Emulation.setTouchEmulationEnabled', { enabled: true });
    // Otherwise a tab in the background stands still.
    await tab.send('Emulation.setFocusEmulationEnabled', { enabled: true });
    await tab.send('Page.addScriptToEvaluateOnNewDocument', { source: `(${watchStillness})()` });
    return page;
  }

  private hear(method: string, params: any) {
    if (method === 'Network.requestWillBeSent') this.requests.add(params.requestId);
    else if (method === 'Network.loadingFinished' || method === 'Network.loadingFailed') this.requests.delete(params.requestId);
    else if (method === 'Runtime.exceptionThrown') this.errors.push(params.exceptionDetails.exception?.description ?? params.exceptionDetails.text);
    else if (method === 'Runtime.consoleAPICalled' && params.type === 'error') this.errors.push(params.args.map((a: any) => a.value ?? a.description).join(' '));
    else if (method === 'Log.entryAdded' && params.entry.level === 'error') this.errors.push([params.entry.text, params.entry.url].filter(Boolean).join(' '));
  }

  /** Throws if something went wrong on the page. */
  check() {
    if (this.tab.broken) throw this.tab.broken;
    if (this.errors.length) throw new Error(`the page had errors:\n${this.errors.join('\n')}`);
  }

  /** Runs a function in the page, which sees only the page and its argument. */
  async ask<T, A extends string | number | undefined = undefined>(ask: (argument: A) => T, argument?: A): Promise<T> {
    this.check();
    const { result, exceptionDetails } = await this.tab.send('Runtime.evaluate', { expression: `(${ask})(${JSON.stringify(argument)})`, returnByValue: true, awaitPromise: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value as T;
  }

  /** Waits until the function returns something true in the page, and returns that. what completes "waited for". */
  async until<T, A extends string | number | undefined = undefined>(what: string, ask: (argument: A) => T, argument?: A): Promise<NonNullable<T>> {
    let latest: unknown;
    for (const end = Date.now() + PATIENCE; Date.now() < end; await pause(TICK)) {
      try {
        const answer = await this.ask(ask, argument);
        if (answer) return answer;
        latest = undefined;
      } catch (error) {
        this.check();
        // The page may be on its way to another address.
        latest = error;
      }
    }
    const words = await this.ask(() => document.getElementById('hint')?.textContent).catch(() => undefined);
    throw new Error(`waited for ${what} in vain${latest ? `: ${(latest as Error).message}` : ''}. The page says “${words ?? ''}”`);
  }

  /** Waits until everything is loaded and nothing moves. */
  async still() {
    const from = await this.ask(() => performance.now());
    let state = '';
    for (const end = Date.now() + PATIENCE; Date.now() < end; await pause(TICK)) {
      const { stillFor, isLoading } = await this.ask((from) => window.stillness!(from), from);
      if (stillFor >= STILL && !isLoading && this.requests.size === 0) return;
      state = `${this.requests.size} requests are under way, ${isLoading ? 'pictures are loading' : 'all pictures are there'}, and the last movement was ${Math.round(stillFor)} ms ago`;
    }
    throw new Error(`waited for the page to be still in vain: ${state}`);
  }

  /** Lets the game play on for some milliseconds of its own time. Only for an animation that has nothing to wait for. */
  async pause(ms: number) {
    const played = () => this.ask(() => window.played!()), from = await played();
    let now = from;
    // Even a slow computer draws two frames in a second, which are a tenth of one to the game.
    for (const end = Date.now() + PATIENCE + 10 * ms; now < from + ms; now = await played()) {
      if (Date.now() > end) throw new Error(`the game played only ${Math.round(now - from)} of ${ms} ms`);
      await pause(10);
    }
  }

  /** Starts a situation of cmd/demo from its beginning, and waits for the Packs tab, or the store if a set arrives there. */
  async start(situation: string) {
    const { errorText } = await this.tab.send('Page.navigate', { url: `${this.address}/demo/start/${situation}` });
    if (errorText) throw new Error(`the demo didn’t open: ${errorText}`);
    await this.until(`the game to start in the situation ${situation}`, () => location.pathname === '/' && document.body.dataset.tab && document.getElementById('tickets-amount')?.textContent);
    await this.still();
  }

  /** Presses a button of the made-up Todoist. The game asks for news as if the player came back to it. */
  async todoist(action: 'complete' | 'break' | 'repair') {
    const { ok, status } = await fetch(`${this.address}/demo/todoist/${action}`, { method: 'POST' });
    if (!ok) throw new Error(`the made-up Todoist answered with status ${status}`);
    await this.ask(() => void dispatchEvent(new Event('online')));
    await this.still();
  }

  async turnTo(tab: 'collection' | 'packs' | 'store') {
    await this.tap(`#tab-${tab}`);
    await this.until(`the tab ${tab}`, (tab) => document.body.dataset.tab === tab, tab);
    await this.still();
  }

  /** The middle of the first element that the selector finds and that can be seen. */
  private find(selector: string): Promise<Point> {
    return this.until(`${selector} to be there`, (selector) => {
      const element = [...document.querySelectorAll(selector)].find((e) => e.checkVisibility() && e.getBoundingClientRect().width > 0);
      if (!element) return undefined;
      element.scrollIntoView({ block: 'nearest' });
      const { x, y, width, height } = element.getBoundingClientRect();
      return { x: x + width / 2, y: y + height / 2 };
    }, selector);
  }

  private get middle(): Point {
    return { x: this.size.width / 2, y: this.size.height * 0.45 };
  }

  /**
   * Taps the middle of an element, or of the screen, with a finger or the mouse. What is drawn in 3D has an unseen
   * button over it for screen readers, whose middle is that of the pack, binder or card.
   */
  async tap(selector?: string) {
    const at = selector ? await this.find(selector) : this.middle;
    await this.press([at, at]);
  }

  /** Flicks from the middle of the screen to the right. */
  async flick() {
    const { x, y } = this.middle;
    await this.press([0, 40, 80, 120, 160].map((dx) => ({ x: x + dx, y })));
  }

  /** Touches the first point, moves over the others and lets go at the last. Its times are made up, so that a busy computer doesn't turn a flick into a drag. */
  private async press(points: Point[]) {
    const { isTouch } = this.size, start = Date.now() / 1000, [first] = points, last = points.at(-1)!;
    const send = (kind: 'Start' | 'Move' | 'End', { x, y }: Point, step: number) => {
      const timestamp = start + step * 0.016;
      if (isTouch) return this.tab.send('Input.dispatchTouchEvent', { type: `touch${kind}`, touchPoints: kind === 'End' ? [] : [{ x, y }], timestamp });
      const type = { Start: 'mousePressed', Move: 'mouseMoved', End: 'mouseReleased' }[kind];
      return this.tab.send('Input.dispatchMouseEvent', { type, x, y, button: 'left', buttons: kind === 'End' ? 0 : 1, clickCount: 1, timestamp });
    };
    await send('Start', first, 0);
    for (const [i, point] of points.entries()) if (i > 0 && (point.x !== first.x || point.y !== first.y)) await send('Move', point, i);
    await send('End', last, points.length);
  }

  /** Takes a picture as it is right now. A scene with several names each step, as in card-1. */
  async shoot(step = '') {
    this.check();
    if (step && !STEP.test(step)) throw new Error(`the step “${step}” needs a name like card-1`);
    const all = [...this.shots.map((shot) => shot.step), step];
    if (all.length > 1 && (all.includes('') || new Set(all).size < all.length)) throw new Error('a scene with several pictures needs a different step for each');
    const { data } = await this.tab.send('Page.captureScreenshot', { format: 'png' });
    this.shots.push({ step, png: Buffer.from(data, 'base64') });
  }
}
