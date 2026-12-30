/** Pixels that turn a page, and the seconds after which another may follow while the wheel keeps turning. */
const ENOUGH = 30, AGAIN = 0.42;
/** Seconds of silence that end a turn of the wheel. */
const SILENCE = 0.13;

/** Makes single pages of the mouse wheel. A trackpad keeps coasting after the fingers left it, which must not turn a second one. */
export class Wheel {
  private sum = 0;
  private quiet = 0;
  /** Seconds since it turned a page, or undefined if it may. */
  private since?: number;
  /** The fastest it went since then slowed down. */
  private slowest = Infinity;

  /** Returns 1 or -1 if a page turns. */
  push(dx: number): 1 | -1 | 0 {
    this.quiet = 0;
    const speed = Math.abs(dx);
    if (this.since !== undefined) {
      this.slowest = Math.min(this.slowest, speed);
      // Coasting only ever slows down, so only a new push is faster.
      if (this.since < AGAIN || speed < this.slowest * 1.6 + 4) return 0;
      this.reset();
    }
    this.sum = Math.sign(this.sum) === -Math.sign(dx) ? dx : this.sum + dx;
    if (Math.abs(this.sum) < ENOUGH) return 0;
    const dir = this.sum > 0 ? 1 : -1;
    this.reset();
    this.since = 0;
    return dir;
  }

  private reset() {
    this.sum = 0;
    this.since = undefined;
    this.slowest = Infinity;
  }

  step(dt: number) {
    if (this.since !== undefined) this.since += dt;
    this.quiet += dt;
    if (this.quiet > SILENCE) this.reset();
  }
}
