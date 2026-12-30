import { Press, type Point } from '../gestures.ts';
import type { Hold, Phase } from './phase.ts';
import type { World } from './world.ts';

const point = (e: PointerEvent): Point => ({ x: e.clientX, y: e.clientY, t: e.timeStamp });

/** Turns pointer events on the canvas into taps, flicks, tilts and holds for the current phase. Returns whether there is a press right now. */
export function listen(canvas: HTMLCanvasElement, world: World, current: () => Phase | undefined) {
  let active: { id: number; press: Press; hold?: Hold } | undefined;

  canvas.addEventListener('pointerdown', (e) => {
    if (active || e.button !== 0) return;
    canvas.setPointerCapture(e.pointerId);
    active = { id: e.pointerId, press: new Press(point(e)), hold: current()?.hold?.(world.at(e.clientX, e.clientY)) };
  });

  canvas.addEventListener('pointermove', (e) => {
    if (!active) {
      if (e.pointerType === 'mouse') {
        world.tiltY.to = ((e.clientX / innerWidth) * 2 - 1) * 0.42;
        world.tiltX.to = ((e.clientY / innerHeight) * 2 - 1) * 0.36;
        canvas.style.cursor = current()?.hover?.(world.at(e.clientX, e.clientY)) ?? '';
      }
      return;
    }
    if (active.id !== e.pointerId) return;
    const { press, hold } = active;
    press.move(point(e));
    if (hold) canvas.style.cursor = 'grabbing';
    if (hold) return hold.move(press, world.at(e.clientX, e.clientY));
    world.tiltY.to = current()?.turnsFreely ? press.dx * 0.0105 : 1.15 * Math.tanh(press.dx * 0.0068);
    world.tiltX.to = 0.95 * Math.tanh(press.dy * 0.0062);
  });

  // Onto a button, or out of the window.
  canvas.addEventListener('pointerleave', (e) => {
    if (!active && e.pointerType === 'mouse') current()?.hover?.();
  });

  const end = (e: PointerEvent) => {
    if (active?.id !== e.pointerId) return;
    const { press, hold } = active;
    active = undefined;
    canvas.style.cursor = '';
    hold?.release(e.type === 'pointercancel');
    world.release();
    if (e.type === 'pointercancel') return;

    const outcome = press.lift(point(e));
    if (outcome.kind === 'tap') current()?.tap?.(e.clientX, e.clientY);
    else if (outcome.kind === 'flick' && !hold) current()?.flick?.(outcome);
  };
  canvas.addEventListener('pointerup', end);
  canvas.addEventListener('pointercancel', end);

  canvas.addEventListener('wheel', (e) => {
    e.preventDefault();
    // A plain wheel only turns up and down. Firefox counts lines instead of pixels.
    const by = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    current()?.wheel?.(e.deltaMode === WheelEvent.DOM_DELTA_LINE ? by * 33 : by);
  }, { passive: false });

  // iOS would scroll and zoom the page.
  document.addEventListener('touchmove', (e) => e.preventDefault(), { passive: false });
  document.addEventListener('gesturestart', (e) => e.preventDefault());
  return () => !!active;
}
