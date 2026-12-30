import { clamp, ease } from '../easing.ts';
import { CARD_H, CARD_W } from '../gl/card.ts';
import type { Ui } from '../ui.ts';
import type { Hand } from './hand.ts';
import type { Phase } from './phase.ts';
import { NEUTRAL, type World } from './world.ts';

const GAP = 0.35;
/** How bright a duplicate is, and a new card behind the one held up. */
const DUPLICATE = 0.18, BEHIND = 0.35;

/** All cards of the pack side by side. */
export class SummaryPhase implements Phase {
  private world: World;
  private ui: Ui;
  private hand: Hand;
  /** The card held up for a closer look, or -1. */
  private inspecting = -1;
  /** Whether every card shows its face. After skipping they are still turning, and nothing may tell what they are. */
  private allTurned = false;

  constructor(world: World, ui: Ui, hand: Hand) {
    this.world = world;
    this.ui = ui;
    this.hand = hand;
    world.calm();
    world.backdrop.tint.copy(NEUTRAL);
    this.inspect(-1);
    const edge = world.view.w / 2 + 5;
    hand.cards.forEach((c, i) => {
      c.group.visible = true;
      c.flip.to = 0;
      c.bendTo = 0;
      c.rate = 7 - i * 0.25;
      if (i < hand.gone) c.group.position.x = clamp(c.group.position.x, -edge, edge);
    });
  }

  get turnsFreely() {
    return this.inspecting >= 0;
  }

  tap(x: number, y: number) {
    const { cards } = this.hand, i = this.inspecting >= 0 ? -1 : this.world.cardAt(x, y, cards);
    if (i < 0 || cards[i].showsFace) this.inspect(i);
  }

  private inspect(i: number) {
    this.inspecting = i;
    this.ui.coverValues(i >= 0);
    this.ui.title(i < 0 ? '' : this.hand.infos[i].name);
    if (i >= 0) this.ui.mark(this.hand.infos[i]);
    this.sayWhatToDo();
  }

  private sayWhatToDo() {
    const isAllNew = this.allTurned && this.hand.infos.every((c) => c.isNew);
    this.ui.say(this.inspecting >= 0 ? 'Tap to put it back' : isAllNew ? 'All new. Tap a card to look closer' : 'Tap a card to look closer');
  }

  step(dt: number) {
    this.layOut(dt);
    this.hand.step(dt);
    if (!this.allTurned && this.hand.cards.every((c) => c.showsFace)) {
      this.allTurned = true;
      this.ui.showEarnings(this.hand.infos);
      this.sayWhatToDo();
    }
    if (this.allTurned) this.placeValues();
  }

  /** Keeps what the duplicates gave on their cards. */
  private placeValues() {
    const { view, camera } = this.world;
    this.hand.cards.forEach(({ group: { position, scale } }, i) => {
      this.ui.placeValue(i, innerWidth / 2 + position.x * view.px, innerHeight / 2 - (position.y - camera.position.y) * view.px, CARD_W * scale.x * view.px * 0.2);
    });
  }

  private layOut(dt: number) {
    const { view, lean, camera } = this.world, { cards } = this.hand, n = cards.length;
    const { edges } = this.ui;
    const top = 70 / view.px, bottom = (118 + edges.bottom) / view.px, height = view.h - top - bottom, width = view.w - (24 + 2 * edges.side) / view.px;
    let best = { s: 0, cols: 3 };
    for (let cols = 2; cols <= n; cols++) {
      const s = Math.min((width / cols - GAP) / CARD_W, (height / Math.ceil(n / cols) - GAP) / CARD_H, 0.62);
      if (s > best.s + 1e-4) best = { s, cols };
    }

    const { s, cols } = best, rows = Math.ceil(n / cols), centre = (bottom - top) / 2 + camera.position.y;
    const rx = clamp(lean.x, -0.5, 0.5) * 0.6, ry = clamp(lean.y, -0.5, 0.5) * 0.6;
    cards.forEach((c, i) => {
      const row = Math.floor(i / cols), inRow = row === rows - 1 ? n - row * cols : cols;
      if (i === this.inspecting) Object.assign(c.to, { x: 0, y: 0.35, z: 5, rx: lean.x, ry: lean.y, rz: 0, s: 0.85 });
      else {
        Object.assign(c.to, {
          x: ((i % cols) - (inRow - 1) / 2) * (CARD_W * s + GAP), y: centre + ((rows - 1) / 2 - row) * (CARD_H * s + GAP), z: 0,
          rx, ry, rz: 0, s,
        });
      }
      if (!c.showsFace) return;
      const lying = !this.hand.infos[i].isNew ? DUPLICATE : this.inspecting >= 0 ? BEHIND : 1;
      c.dim.value += ((i === this.inspecting ? 1 : lying) - c.dim.value) * ease(9.75, dt);
    });
  }
}
