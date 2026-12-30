/** A pointer event: pixels on the screen, and milliseconds. */
export type Point = { x: number; y: number; t: number };

/** What a press turned out to be. Speeds are in pixels per second. */
export type Outcome =
  | { kind: 'tap' }
  | { kind: 'drag' }
  | { kind: 'flick'; dir: 1 | -1; vx: number; vy: number };

/** One finger from touching the screen to leaving it. */
export class Press {
  dx = 0;
  dy = 0;
  private start: Point;
  private trail: Point[];
  private furthest = 0;

  constructor(start: Point) {
    this.start = start;
    this.trail = [start];
  }

  move(p: Point) {
    this.dx = p.x - this.start.x;
    this.dy = p.y - this.start.y;
    this.furthest = Math.max(this.furthest, Math.hypot(this.dx, this.dy));
    this.trail.push(p);
    // One point from before the last 90 ms stays, because a slow frame can leave no other to measure from.
    while (this.trail.length > 2 && p.t - this.trail[1].t > 90) this.trail.shift();
  }

  /** Only lifting the finger tells a flick from a drag, so a drag follows the finger from its first pixel. */
  lift(p: Point): Outcome {
    // A finger that holds still sends no moves, so only this shows that it stopped.
    this.move(p);
    const { dx, dy } = this, ms = p.t - this.start.t;
    if (this.furthest < 10 && ms < 350) return { kind: 'tap' };

    const sideways = Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy) * 1.3;
    const from = this.trail[0], speed = Math.abs(p.x - from.x) / Math.max(8, p.t - from.t);
    if (ms < 260 && sideways && speed > 0.25) {
      return { kind: 'flick', dir: dx > 0 ? 1 : -1, vx: (dx / ms) * 1000, vy: (dy / ms) * 1000 };
    }
    return { kind: 'drag' };
  }
}
