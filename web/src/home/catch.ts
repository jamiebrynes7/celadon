import { clamp, smooth } from '../easing.ts';

type Span = readonly [from: number, to: number];

/** When everything happens, in seconds from letting go. */
type Script = {
  /** The ball is open. */
  open: number;
  /** The pack turns into light, which the ball draws in before the halves shut. Without these it floats over the open ball. */
  glow?: Span;
  drop?: Span;
  shut?: Span;
  wobbles: readonly number[];
  /** It goes no further than this until the server has answered. */
  ready: number;
  click?: number;
  /** The light grows, until the ball bursts open. */
  swell?: Span;
  /** Light or darkness covers the table, and then the opening has the screen. */
  cover: Span;
};

export const WOBBLE = 0.34;

export const SCRIPTS = {
  catch: { open: 0.26, glow: [0.2, 0.42], drop: [0.4, 0.78], shut: [0.72, 0.92], wobbles: [1.16, 1.54, 1.92], ready: 2.3, click: 2.32, swell: [2.42, 2.77], cover: [2.86, 3.36] },
  /** A torn pack was caught before. */
  carryOn: { open: 0.26, wobbles: [], ready: 0.38, cover: [0.38, 0.62] },
  /** The same for players who want less motion. */
  calmCatch: { open: 0.4, glow: [0.2, 0.6], drop: [0.5, 1], shut: [0.95, 1.3], wobbles: [], ready: 1.4, swell: [1.4, 1.65], cover: [1.6, 2.05] },
  calmCarryOn: { open: 0.4, wobbles: [], ready: 0.42, cover: [0.42, 0.72] },
} satisfies Record<string, Script>;

/** Seconds from the server's no until the pack is let out. */
const LET_OUT = 0.22;

/** What the ball and the pack look like at one moment. Everything goes from 0 to 1 unless it says otherwise. */
export type Moment = {
  /** How far the halves are apart. It goes past 1 for an instant. */
  open: number;
  /** How far the pack has turned into light. */
  glow: number;
  /** How far the ball has drawn it in. */
  drop: number;
  /** The ball has the pack, so it can't be seen, and it doesn't come out again as a pack. */
  isInside: boolean;
  /** The ball's turn to the left and right, from -1 to 1. */
  wobble: number;
  /** The light of the button. */
  button: number;
  /** The light inside grows before the burst. */
  swell: number;
  /** How far the opening has covered the table. */
  cover: number;
};

export type Beat = 'open' | 'shut' | 'wobble' | 'click' | 'burst';

/** Goes past 1 and comes back. */
const spring = (x: number) => 1 + 2.4 * (x - 1) ** 3 + 1.4 * (x - 1) ** 2;

/**
 * How the ball catches a pack. It knows nothing of the pack but that the server
 * has answered, so it can't hint at what is inside.
 */
export class Catch {
  /** Negative while the pack is still on its way. */
  private t: number;
  private script: Script;
  private isCalm: boolean;
  private isAnswered = false;
  /** Seconds since the server refused. */
  private refused?: number;
  /** Seconds since it had to wait for the server. */
  private waited = 0;

  /** flight is how many seconds the pack takes to get to the ball. */
  constructor(kind: 'catch' | 'carryOn', isCalm: boolean, flight = 0) {
    this.script = SCRIPTS[isCalm ? (kind === 'catch' ? 'calmCatch' : 'calmCarryOn') : kind];
    this.isCalm = isCalm;
    this.t = -flight;
  }

  /** The server opened the pack. */
  answer() {
    this.isAnswered = true;
  }

  /** The server didn't open it, so the ball lets it out. */
  refuse() {
    this.refused ??= 0;
  }

  /** Goes on to the burst, or to waiting for the server. Before the halves are shut there is nothing to skip. */
  skip() {
    const { script: { shut, swell, ready }, t } = this;
    if (!shut || !swell || t < shut[1] || this.refused !== undefined) return;
    this.t = Math.max(t, this.isAnswered ? swell[0] : ready);
  }

  get isFlying() {
    return this.t < 0;
  }

  /** The opening can take over. */
  get isOver() {
    return this.t >= this.script.cover[1];
  }

  /** The pack can go back to its pile. */
  get isLetOut() {
    return this.refused !== undefined && this.refused >= LET_OUT;
  }

  /** Moves on, and returns what happened on the way. */
  step(dt: number): Beat[] {
    const { script: { shut, wobbles, ready, click, swell }, t: before } = this;
    if (this.refused !== undefined) {
      this.refused += dt;
      return [];
    }
    this.t = this.isAnswered ? before + dt : Math.max(before, Math.min(before + dt, ready));
    if (this.t === before) this.waited += dt;
    const passed = (at: number | undefined, beat: Beat) => (at !== undefined && before < at && this.t >= at ? [beat] : []);
    return [
      ...(before <= 0 && this.t > 0 ? ['open' as const] : []), ...passed(shut?.[1], 'shut'), ...wobbles.flatMap((at) => passed(at, 'wobble')),
      ...passed(click, 'click'), ...passed(swell?.[1], 'burst'),
    ];
  }

  get moment(): Moment {
    const { t, script: { open, glow, drop, shut, wobbles, click, swell, cover }, isCalm, refused } = this;
    const rise = isCalm ? smooth(0, open, t) : spring(clamp(t / open, 0, 1));
    const isShut = shut ? smooth(...shut, t) ** 2 : 0, burst = swell ? smooth(swell[1] - 0.02, swell[1] + (isCalm ? 0.35 : 0.1), t) : 0;
    const out = refused === undefined ? 0 : smooth(0, isCalm ? LET_OUT : 0.12, refused);
    // Slowly at first, and then all at once.
    const dropped = (drop ? clamp((t - drop[0]) / (drop[1] - drop[0]), 0, 1) ** 2 : 0) * (1 - out);

    let wobble = 0, button = 0;
    wobbles.forEach((at, i) => {
      const part = (t - at) / WOBBLE;
      if (part <= 0 || part >= 1) return;
      wobble = (i % 2 ? -1 : 1) * Math.sin(part * Math.PI * 2) * (1 - part * 0.45);
      button = Math.sin(part * Math.PI);
    });
    if (click !== undefined) button = Math.max(button, smooth(click, click + 0.06, t) * (1 - smooth(click + 0.11, click + 0.46, t)));
    // It glows steadily while it waits, and more and more before the burst.
    const waiting = smooth(0, 0.4, this.waited) * (isCalm ? 0.8 : 0.65 + 0.3 * Math.sin(this.waited * 5)), swelling = swell ? smooth(...swell, t) : 0;
    return {
      open: Math.max(t > 0 ? rise * (1 - isShut) : 0, burst * 1.25, isShut * out), glow: (glow ? smooth(...glow, t) : 0) * (1 - out), drop: dropped,
      isInside: isShut > 0.98 && out < 0.05,
      wobble: wobble * (1 - out), button: Math.max(button, waiting, swelling) * (1 - out), swell: swelling, cover: smooth(...cover, t),
    };
  }
}
