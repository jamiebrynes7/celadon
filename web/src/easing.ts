export const clamp = (x: number, a: number, b: number) => Math.min(b, Math.max(a, x));

export const smooth = (a: number, b: number, x: number) => {
  const t = clamp((x - a) / (b - a), 0, 1);
  return t * t * (3 - 2 * t);
};

/** Frame-rate independent approach factor. */
export const ease = (rate: number, dt: number) => 1 - Math.exp(-rate * dt);

export class Spring {
  v = 0;
  x: number;
  to: number;
  freq: number;
  damp: number;

  constructor(x = 0, to = 0, freq = 9, damp = 0.7) {
    this.x = x;
    this.to = to;
    this.freq = freq;
    this.damp = damp;
  }

  step(dt: number) {
    // Substeps keep it stable when a frame is dropped.
    const n = Math.max(1, Math.ceil(dt / 0.008)), h = dt / n;
    for (let i = 0; i < n; i++) {
      this.v += (this.freq * this.freq * (this.to - this.x) - 2 * this.damp * this.freq * this.v) * h;
      this.x += this.v * h;
    }
    return this.x;
  }

  set(x: number) {
    this.x = this.to = x;
    this.v = 0;
  }
}
