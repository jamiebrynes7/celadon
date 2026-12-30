import { clamp, ease, smooth } from './easing.ts';

type AskPermission = { requestPermission?: () => Promise<string> };

/** Phone tilt relative to how it is being held, in radians. Stays 0 when motion is unavailable. */
export class Motion {
  x = 0; y = 0;
  private rest?: { p: number; r: number };
  private raw?: { p: number; r: number };
  private last?: { p: number; r: number };
  private speed = 0;
  readonly isAvailable = 'DeviceOrientationEvent' in globalThis;
  /** Whether the browser shares motion only after ask(). */
  readonly needsTap = typeof (globalThis.DeviceOrientationEvent as unknown as AskPermission | undefined)?.requestPermission === 'function';

  /** Starting again changes nothing. */
  start() {
    addEventListener('deviceorientation', this.follow);
  }
  /** The tilt goes back to straight on, and stays there. */
  stop() {
    removeEventListener('deviceorientation', this.follow);
    this.raw = this.rest = this.last = undefined;
    this.speed = 0;
  }
  private follow = (e: DeviceOrientationEvent) => {
    if (e.beta === null || e.gamma === null) return;
    // Work from gravity: beta and gamma themselves jump when the phone is held upright.
    const rad = Math.PI / 180, b = e.beta * rad, g = e.gamma * rad;
    const X = Math.cos(b) * Math.sin(g), Y = Math.sin(b), Z = Math.cos(b) * Math.cos(g);
    const a = ((screen.orientation?.angle ?? 0) + 360) % 360;
    const [sx, sy] = a === 90 ? [Y, -X] : a === 270 ? [-Y, X] : [X, Y];
    this.raw = { p: Math.atan2(sy, Z), r: Math.asin(clamp(sx, -1, 1)) };
    this.rest ??= { ...this.raw };
  };
  /** Resolves to the player's answer. iPhones only ask while they handle a tap. Otherwise there is only an answer if they still know it. */
  async ask() {
    const answer = await (DeviceOrientationEvent as unknown as AskPermission).requestPermission?.().catch(() => undefined);
    return answer === 'granted' || answer === 'denied' ? answer : undefined;
  }
  /** Makes the way the phone is held right now the straight-on view. */
  centre() { if (this.raw) this.rest = { ...this.raw }; }
  step(dt: number) {
    if (!this.raw || !this.rest) {
      const s = ease(14, dt);
      this.x -= this.x * s; this.y -= this.y * s;
      return;
    }
    const MAX = 0.55, wrap = (x: number) => Math.atan2(Math.sin(x), Math.cos(x)), { raw, rest } = this;
    // The more upright the phone, the less of a sideways turn gravity shows; make up for it.
    const gain = 1 / Math.max(0.5, Math.cos(rest.p));
    // However the phone is held, holding it still means "straight on": the centre moves to
    // the current pose within about a second of rest, and hardly at all while it is moving.
    const last = this.last ?? raw, v = Math.hypot(wrap(raw.p - last.p), (raw.r - last.r) * gain) / Math.max(dt, 0.004);
    this.last = { ...raw }; this.speed += (v - this.speed) * ease(v > this.speed ? 30 : 4, dt);
    const follow = ease(2.4 - 2.25 * smooth(0.12, 0.45, this.speed), dt);
    rest.p += wrap(raw.p - rest.p) * follow; rest.r += (raw.r - rest.r) * follow;
    let dp = wrap(raw.p - rest.p);
    let dr = (raw.r - rest.r) * gain;
    // Past the limit the centre is dragged along, so turning back responds at once.
    if (Math.abs(dp) > MAX) { rest.p = raw.p - Math.sign(dp) * MAX; dp = Math.sign(dp) * MAX; }
    if (Math.abs(dr) > MAX) { rest.r = raw.r - (Math.sign(dr) * MAX) / gain; dr = Math.sign(dr) * MAX; }
    const s = ease(14, dt);
    this.x += (dp - this.x) * s; this.y += (dr - this.y) * s;
  }
}
