import { Spring, clamp, ease } from './easing.ts';

/** How far ahead a flick aims, in seconds of its speed. */
const COAST = 0.32;
/** How far the wall gives when it's pulled past its end. */
const GIVE = 2.2;

/** Where along the wall the player looks. It follows the finger, coasts after a flick, and stops at a lane if there is a step. */
export class Scroll {
  private spring = new Spring(0, 0, 6.5, 1);
  private min = 0;
  private max = 0;
  private step_ = 0;
  /** Seconds until it settles after the mouse wheel, which doesn't say when it stops. */
  private pushed = 0;
  /** Where the wheel started from. */
  private origin = 0;
  /** Where the finger holds it, while it does. */
  private held?: { from: number; at: number };

  /** step is the distance between two places to stop at, or 0 to stop anywhere. */
  bound(min: number, max: number, step: number) {
    if (min === this.min && max === this.max && step === this.step_) return;
    // Keeps the same part of the wall in view when the screen is turned.
    const part = this.max > this.min ? (this.spring.to - this.min) / (this.max - this.min) : 0;
    Object.assign(this, { min, max: Math.max(min, max), step_: step });
    this.spring.set(this.settle(min + part * (this.max - min)));
  }

  get x() {
    return this.spring.x;
  }

  get speed() {
    return this.spring.v;
  }

  grab() {
    this.pushed = 0;
    this.held = { from: this.spring.x, at: this.spring.x };
  }

  /** The finger is this far from where it took hold. */
  drag(dx: number) {
    if (!this.held) return;
    const to = this.held.from - dx, over = to - clamp(to, this.min, this.max);
    this.held.at = to - over + GIVE * Math.tanh(over / (GIVE * 2));
  }

  release() {
    if (!this.held) return;
    this.held = undefined;
    this.goTo(this.spring.x + this.spring.v * COAST);
  }

  goTo(x: number) {
    this.spring.to = this.settle(x);
  }

  /** Moves on by a turn of the mouse wheel. */
  push(dx: number) {
    if (this.pushed <= 0) this.origin = this.spring.to;
    this.spring.to = clamp(this.spring.to + dx, this.min, this.max);
    this.pushed = 0.16;
  }

  /** A single notch goes one lane further, or the wheel would do nothing when it's turned slowly. A finger that rests on a trackpad moves less. */
  private stopWheel() {
    const { spring, origin } = this, isNudge = Math.abs(spring.to - origin) < this.step_ * 0.1;
    this.goTo(!isNudge && this.settle(spring.to) === this.settle(origin) ? origin + Math.sign(spring.to - origin) * this.step_ : spring.to);
  }

  private settle(x: number) {
    const { min, max, step_: step } = this;
    return clamp(step ? min + Math.round((x - min) / step) * step : x, min, max);
  }

  step(dt: number) {
    const { spring, held } = this;
    if (this.pushed > 0 && (this.pushed -= dt) <= 0) this.stopWheel();
    if (!held) return void spring.step(dt);
    // The speed is smoothed, because pointer events don't come in time with the frames.
    const before = spring.x;
    spring.x += (held.at - before) * ease(45, dt);
    spring.v += ((spring.x - before) / Math.max(dt, 0.004) - spring.v) * ease(25, dt);
    spring.to = spring.x;
  }
}
