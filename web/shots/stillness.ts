/** For how many milliseconds nothing has moved, and whether pictures in view are still loading. */
export type Stillness = { stillFor: number; isLoading: boolean };

declare global {
  interface Window {
    /** Movement counts from a time on, by performance.now(): what was tapped just before may not have begun to move. */
    stillness?: (from: number) => Stillness;
    /** For how many milliseconds the game has played, by its own clock. */
    played?: () => number;
  }
}

/**
 * Runs in the page ahead of its own scripts, so it can't use anything from outside. It watches whether anything moves, so that
 * the page needn't tell. What only a shader moves, such as light, it can't see. Three.js announces its scenes to
 * __THREE_DEVTOOLS__, which is there for its developer tools.
 */
export function watchStillness() {
  /** Slower than this counts as still, in units per second: what hangs or is held up always sways a little. */
  const SWAY = 0.35;
  type Item = { id: number; matrixWorld: { elements: number[] } };
  type Scene = { isScene?: boolean; traverseVisible(visit: (item: Item) => void): void };
  type Renderer = { info?: { memory: { textures: number } } };
  const scenes: Scene[] = [], renderers: Renderer[] = [], announced = new EventTarget();
  announced.addEventListener('observe', (e) => {
    const { detail } = e as CustomEvent<Scene & Renderer>;
    if (detail.isScene) scenes.push(detail);
    else if (detail.info) renderers.push(detail);
  });
  Object.assign(window, { __THREE_DEVTOOLS__: announced });

  let before = new Map<number, number[]>(), textures = 0, page = '', last = performance.now(), movedAt = last, played = 0;
  const look = (now: number) => {
    requestAnimationFrame(look);
    const dt = (now - last) / 1000;
    if (dt <= 0) return;
    last = now;
    // As game.ts does it, so the game falls behind the clock while the computer is busy.
    played += Math.min(dt, 0.05) * 1000;
    const places = new Map<number, number[]>();
    let moves = false;
    for (const scene of scenes) scene.traverseVisible(({ id, matrixWorld }) => {
      const place = [...matrixWorld.elements], was = before.get(id);
      places.set(id, place);
      moves ||= !was || place.some((x, i) => Math.abs(x - was[i]) > SWAY * dt);
    });
    const loaded = renderers.reduce((sum, { info }) => sum + info!.memory.textures, 0);
    // Also what the page writes and places by itself, such as a number that counts up.
    const html = document.body?.outerHTML ?? '';
    if (moves || html !== page || places.size !== before.size || loaded !== textures || document.getAnimations().some((a) => a.playState === 'running' && a.effect?.getComputedTiming().endTime !== Infinity)) movedAt = now;
    before = places;
    textures = loaded;
    page = html;
  };
  requestAnimationFrame(look);

  window.played = () => played;
  window.stillness = (from) => ({
    stillFor: last - Math.max(movedAt, from),
    isLoading: document.fonts.status === 'loading' || [...document.images].some((image) => {
      const { top, bottom } = image.getBoundingClientRect();
      return !image.complete && bottom > 0 && top < innerHeight;
    }),
  });
}
