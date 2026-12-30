import { Euler, Vector3 } from 'three';
import { isCalm } from '../calm.ts';
import { clamp, ease } from '../easing.ts';
import type { Outcome } from '../gestures.ts';
import { CARD_H, CARD_T, CARD_W } from '../gl/card.ts';
import type { Ui } from '../ui.ts';
import type { Hand } from './hand.ts';
import type { Phase } from './phase.ts';
import { Reveal } from './reveal.ts';
import { GOLD, NEUTRAL, typeLight, type World } from './world.ts';

/** How bright a duplicate is once it is turned over. It can still be looked at, so more than in the summary. */
const DUPLICATE = 0.4;
/** How many seconds a new card wobbles. By then it can't be seen any more. */
const WOBBLE = 1.4;

/** The cards in the player's hand, face down, turned and put away one by one. */
export class StackPhase implements Phase {
  private world: World;
  private ui: Ui;
  private hand: Hand;
  private onDone: () => void;
  private onTurned: (count: number) => void;
  /** Set once the last card is on top. */
  private reveal?: Reveal;
  /** The card that was marked last. */
  private greeted = -1;
  /** That card's, if it is new. t is how long it has lasted. */
  private wobble?: { t: number; side: 1 | -1; pace: number };

  /** onTurned is called with how many cards are turned over, each time another one is. */
  constructor(world: World, ui: Ui, hand: Hand, onTurned: (count: number) => void, onDone: () => void) {
    this.world = world;
    this.ui = ui;
    this.hand = hand;
    this.onTurned = onTurned;
    this.onDone = onDone;
    this.announce();
  }

  /** In the stack a card stops short of edge-on: seen from behind, the stack would give the last card away. */
  get turnsFreely() {
    return !!this.reveal?.isShown;
  }

  /** The card on top. */
  private get index() {
    return this.hand.gone;
  }

  private get top() {
    return this.hand.cards[this.index];
  }

  private get topIsFaceDown() {
    return this.top.flip.to !== 0;
  }

  tap() {
    if (this.topIsFaceDown || this.reveal) this.advance(1, 0, 0);
    else this.ui.say('Flick for the next card');
  }

  flick({ dir, vx, vy }: Extract<Outcome, { kind: 'flick' }>) {
    const { px } = this.world.view;
    this.advance(dir, vx / px, -vy / px);
  }

  private advance(dir: 1 | -1, vx: number, vy: number) {
    if (this.reveal) {
      if (this.topIsFaceDown) this.reveal.begin();
      else if (this.reveal.isSettled) this.onDone();
    } else if (this.topIsFaceDown) this.turn(dir);
    else this.putAway(dir, vx, vy);
  }

  private turn(dir: 1 | -1) {
    const { flip } = this.top;
    flip.x = -dir * Math.PI;
    flip.to = 0;
    flip.freq = 11;
    flip.damp = 0.72;
    this.world.sweepLight(0.9);
    navigator.vibrate?.(8);
    this.onTurned(this.index + 1);
    this.announce();
  }

  private putAway(dir: 1 | -1, vx: number, vy: number) {
    const c = this.top;
    this.hand.gone++;
    c.rate = clamp(5 + Math.abs(vx) * 0.12, 6, 11);
    Object.assign(c.to, { x: dir * (this.world.view.w / 2 + 7), y: 0.35 + clamp(vy * 0.12, -4, 4), z: 3, ry: dir * 0.5, rx: 0, rz: -dir * 0.35, s: 1 });
    c.bendTo = 1.4;
    navigator.vibrate?.(5);
    this.world.sweepLight(0.55);
    this.announce();
  }

  private announce() {
    const { ui, hand, index } = this, { backdrop } = this.world, down = this.topIsFaceDown;
    // Neither the colour nor the name may give a face-down card away.
    backdrop.tint.copy(down ? NEUTRAL : typeLight(hand.infos[index].type)).lerp(NEUTRAL, 0.45);
    ui.title(down ? '' : hand.infos[index].name);
    if (index === hand.last) {
      this.reveal = new Reveal(this.world, ui, this.top, hand.infos[index], () => this.onTurned(index + 1));
      ui.say('Last card. Tap to turn it over');
    } else if (index === 0) ui.say(down ? 'Tap to turn it over' : 'Flick for the next card, or drag to turn it');
    else ui.say(`${index + 1} of ${hand.cards.length}`);
  }

  step(dt: number) {
    const { hand, index, world } = this;
    this.layOut();
    hand.step(dt);
    this.greet();
    this.stepWobble(dt);
    this.dimDuplicates(dt);
    hand.cards.forEach((c, i) => {
      if (i < index && Math.abs(c.group.position.x) > world.view.w / 2 + 6) c.group.visible = false;
    });
    this.reveal?.step(dt);
  }

  /** Whether something may show that a card is new or a duplicate. The last card's spin comes first, because that is the high point. */
  private mayTell(i: number) {
    return this.hand.cards[i].showsFace && (i !== this.hand.last || !!this.reveal?.isSettled);
  }

  /** Marks a card. A new one also wobbles, and gold flies off its edges, except for the last card, which has its own show. */
  private greet() {
    const { index, hand } = this;
    if (this.greeted === index || !this.mayTell(index)) return;
    this.greeted = index;
    this.ui.mark(hand.infos[index]);
    if (!hand.infos[index].isNew || index === hand.last || isCalm()) return;
    const { sparks, backdrop } = this.world;
    // Every card a little differently.
    this.wobble = { t: 0, side: Math.random() < 0.5 ? -1 : 1, pace: 0.85 + Math.random() * 0.3 };
    backdrop.flash = 0.35;
    this.world.sweepLight(1.5);
    for (const side of [-1, 1]) {
      sparks.emit(14, () => [side * CARD_W / 2, 0.35 + (Math.random() - 0.5) * CARD_H, -0.3], () => [side * (2 + Math.random() * 9), (Math.random() - 0.3) * 8, Math.random() * 4], GOLD, { size: 0.7, span: 1.1, drag: 2.6, fall: 3.5 });
      sparks.emit(8, () => [(Math.random() - 0.5) * CARD_W, 0.35 + side * CARD_H / 2, -0.3], () => [(Math.random() - 0.5) * 8, side * (2 + Math.random() * 7), Math.random() * 4], GOLD, { size: 0.7, span: 1.1, drag: 2.6, fall: 3.5 });
    }
  }

  /** Runs after the card has moved, because the wobble is on top of that. */
  private stepWobble(dt: number) {
    const { wobble } = this;
    if (!wobble) return;
    wobble.t += dt;
    if (this.greeted !== this.index || wobble.t > WOBBLE) return void (this.wobble = undefined);
    const { group } = this.top, { t, side, pace } = wobble, swell = t / 0.1;
    // Two rhythms that never line up, each dying out by itself, look like a card in a hand and not like a machine.
    group.rotation.z += side * 0.042 * Math.exp(-4.6 * t) * Math.sin(33 * pace * t);
    group.rotation.y += side * 0.11 * Math.exp(-3.8 * t) * Math.sin(21 * pace * t);
    group.scale.setScalar(1 + 0.05 * swell * Math.exp(1 - swell));
  }

  private dimDuplicates(dt: number) {
    this.hand.cards.forEach(({ dim }, i) => {
      if (this.mayTell(i) && !this.hand.infos[i].isNew) dim.value += (DUPLICATE - dim.value) * ease(6, dt);
    });
  }

  private layOut() {
    const { x: rx, y: ry } = this.world.lean, tilt = new Euler(rx, ry, 0), at = new Vector3();
    this.hand.cards.forEach((c, i) => {
      if (i < this.index) return;
      // A turning card needs half its width of room, or it cuts through the stack behind it.
      const lift = i === this.index ? Math.abs(Math.sin(c.flip.x)) * (CARD_W / 2 + 0.2) : 0;
      // The whole stack tilts as one block, which keeps the next card hidden.
      at.set(0, 0, -(i - this.index) * CARD_T * 1.25 + lift).applyEuler(tilt);
      Object.assign(c.to, { x: at.x, y: at.y + 0.35, z: at.z, rx, ry, rz: 0, s: 1 });
      c.rate = 26;
      c.group.visible = i < this.index + 5;
    });
  }
}
