import { Group, type Texture, type Vector3 } from 'three';
import { designOf, type HomeInfo, type WaitingPack } from '../api.ts';
import { isCalm } from '../calm.ts';
import { clamp, ease } from '../easing.ts';
import type { Press } from '../gestures.ts';
import type { PackArt } from '../gl/art.ts';
import type { Hold, Phase } from '../opening/phase.ts';
import { Scroll } from '../scroll.ts';
import { NEUTRAL, type World } from '../opening/world.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';
import type { Session } from '../session.ts';
import type { Ui } from '../ui.ts';
import { Catcher, HELD } from './catcher.ts';
import type { Choice } from './choice.ts';
import { AWAY, FAN, TORN, layOutHome, type HomeLayout, type Place } from './layout.ts';
import { Shadow } from './pack-light.ts';
import { pilesOf, type SetPile } from './piles.ts';
import { ShelfPack } from './shelf-pack.ts';
import { TABLE } from './table.ts';

/** The pictures of everything that lies on home: the packs by their design, and the card backs by their set. */
export type HomeArt = { packs: Map<string, PackArt>; cardBacks: Map<string, Texture> };

/** A pack that can be seen. */
type Lying = { id: number; shelf: ShelfPack; shadow: Shadow };

/** The packs of a set, without the one in the player's hand. */
type Pile = SetPile & {
  /** The ones that can be seen, from the bottom up. */
  top: Lying[];
};

type Taken = { choice: Choice; shelf: ShelfPack; shadow: Shadow };

/** More than this can't be told apart, so the number says the rest. */
const PILE = 3;
/** How far away the table is out of view, in widths or heights of the screen. */
const HIDDEN = 1.6;
/** It comes back from below after an opening. */
const BELOW = { x: 0, y: -AWAY };
/** How thick a pack is that lies on others, in its own size. */
const THICK = 1.25;

/** The Packs tab: a table with the packs there are to open, face up, and the ball that opens them. */
export class HomePhase implements Phase {
  readonly turnsFreely = false;
  private world: World;
  private ui: Ui;
  private wrinkle: Texture;
  private session: Pick<Session, 'trouble' | 'clearTrouble'>;
  private onChosen: (choice: Choice) => void;

  private info?: HomeInfo;
  private art?: HomeArt;
  private layout: HomeLayout;
  /** Along the packs, if they don't all fit. */
  private scroll = new Scroll();
  /** The last press stopped a scroll, so it didn't mean a pack. */
  private stopped = false;
  private piles: Pile[] = [];
  /** From the front to the back. */
  private torn: Lying[] = [];
  /** The pack in the player's hand or in the ball. */
  private taken?: Taken;
  /** The pack that glides back to its place. */
  private returning?: ShelfPack;
  /** Everything there is, so that it leaves the screen together. */
  private root = new Group();
  private catcher: Catcher;
  /** Settles what the ball does with its pack. */
  private onCaught?: () => void;
  private onLetOut?: () => void;
  /** Where the table is while another tab or an opening has the screen, in widths and heights of it. */
  private away?: { x: number; y: number };
  private hovered?: Pile | 'half-open';

  constructor(world: World, ui: Ui, wrinkle: Texture, session: Pick<Session, 'trouble' | 'clearTrouble'>, onChosen: (choice: Choice) => void) {
    this.world = world;
    this.ui = ui;
    this.wrinkle = wrinkle;
    this.session = session;
    this.onChosen = onChosen;
    this.layout = this.layOut();
    this.away = BELOW;
    this.root.position.y = -world.view.h * AWAY;
    this.catcher = new Catcher(world, this.root, this.layout);
    world.scene.add(this.root);
    ui.home.onFocus = (i) => this.reveal(i);
    ui.home.onPile = (i) => (this.isBusy ? this.skip() : this.place(this.takeWaiting(this.piles[i])));
    ui.home.halfOpen.onclick = () => (this.isBusy ? this.skip() : this.place(this.takeHalfOpen(0)));
    ui.home.onSkip = () => this.skip();
  }

  /** The ball has a pack, so what the server says about home is about to change. */
  get isBusy() {
    return this.catcher.isCatching;
  }

  /** The player doesn't want to wait for what the ball does. */
  skip() {
    this.catcher.skip();
  }

  /** The player has a pack in their hand. */
  get isHeld() {
    return !!this.taken;
  }

  /** The player has no pack in their hand, the ball has none, and none is on its way back to its place. */
  get isQuiet() {
    return !this.isHeld && !this.returning;
  }

  /** show must follow, with what there is now. */
  enter() {
    this.away = undefined;
    this.world.backdrop.tint.copy(NEUTRAL);
    this.world.backdrop.dark = 0;
    this.ui.title('');
  }

  /** Makes way for a tab, to the side that is away from it. A table that is out of view already waits there for its return. */
  makeWay(tab: 'collection' | 'store') {
    if (this.taken) this.putBack();
    const wasHidden = !this.root.visible;
    this.leave({ x: tab === 'store' ? -AWAY : AWAY, y: 0 });
    if (wasHidden) this.root.position.set(this.away!.x * this.world.view.w, 0, 0);
  }

  private leave(to: { x: number; y: number }) {
    this.away = to;
    this.ui.home.root.hidden = true;
  }

  private aimAll() {
    for (const pile of this.piles) pile.top.forEach((_, i) => this.aimPile(pile, i));
    this.torn.forEach(({ shelf }, i) => this.aimTorn(shelf, i, this.torn.length));
  }

  show(info: HomeInfo, art: HomeArt) {
    const known = this.info?.waiting;
    this.info = info;
    this.art = art;
    // New packs come flying, but those that were there while the player was away lie there already.
    const isThere = Math.hypot(this.root.position.x, this.root.position.y) < 1;
    const arrivals = known || isThere ? info.waiting.filter(({ id }) => !known?.some((w) => w.id === id)) : [], latest = arrivals.at(-1);
    this.refresh(arrivals);
    if (known && latest) this.reveal(this.piles.findIndex(({ set }) => set.id === latest.set.id));
  }

  /** The server opened the pack in the ball. Resolves once the ball has burst open, and the opening can start. */
  caught() {
    this.catcher.answer();
    return new Promise<void>((done) => { this.onCaught = done; });
  }

  /** The server didn't open it. Resolves once the ball has let it out, and it's on its way back. */
  refuse() {
    this.catcher.refuse();
    return new Promise<void>((done) => { this.onLetOut = done; });
  }

  /** Hands over the pack in the ball, and clears everything else away. */
  handOver(): ShelfPack {
    if (!this.taken) throw new Error('the ball has no pack');
    const { shelf, shadow } = this.taken;
    this.taken = undefined;
    this.catcher.letGo(shelf);
    shadow.dispose();
    shelf.moveTo(this.world.scene);
    // The light of the burst hides it.
    this.leave(BELOW);
    this.root.position.set(0, BELOW.y * this.world.view.h, 0);
    // Until show is called again, because the opening changes it.
    this.info = undefined;
    return shelf;
  }

  private get waiting() {
    return (this.info?.waiting ?? []).filter(({ id }) => id !== this.taken?.choice.id);
  }

  private get halfOpen() {
    return (this.info?.halfOpen ?? []).filter((o) => o.id !== this.taken?.choice.id);
  }

  /** Puts out as many packs as there are, and says so. The new ones among them fly onto their piles. */
  private refresh(arrivals: WaitingPack[] = []) {
    const { info, art, ui } = this;
    if (!info || !art) return;
    this.sortPiles(info);
    for (const pile of this.piles) this.stack(pile, art, arrivals);

    const front = this.halfOpen.slice(0, TORN);
    const lying = this.torn;
    this.torn = front.map((o, i) => {
      const pictures = art.packs.get(designOf(o))!, cardBack = art.cardBacks.get(o.set.id)!;
      const there = lying.find((t) => t.id === o.id);
      there?.shelf.setArt(pictures.front, pictures.back);
      there?.shelf.showProgress(o.cards, o.seen, cardBack);
      if (there) return there;
      const pack = this.lay(o.id, pictures);
      pack.shelf.showProgress(o.cards, o.seen, cardBack);
      this.aimTorn(pack.shelf, i, front.length);
      pack.shelf.snap();
      return pack;
    });
    for (const t of lying) if (!this.torn.includes(t)) this.clear(t);
    for (const { top } of this.piles) top.forEach(({ shelf }, i) => { shelf.order = -60 + i; });
    this.torn.forEach((t, i) => { t.shelf.order = -30 - i; });

    if (this.away) return;
    ui.home.root.hidden = false;
    ui.home.count(this.piles, this.halfOpen);
    this.tell();
  }

  /** That of the pack in the player's hand stays, so that nothing moves under it. */
  private sortPiles({ waiting, store }: HomeInfo) {
    const before = this.piles;
    this.piles = pilesOf(waiting, store.lanes).map(({ set, packs }) => ({
      set,
      packs: packs.filter(({ id }) => id !== this.taken?.choice.id),
      top: before.find((p) => p.set.id === set.id)?.top ?? [],
    }));
    for (const { set, top } of before) if (!this.piles.some((p) => p.set.id === set.id)) top.forEach((l) => this.clear(l));
    this.layout = this.layOut();
  }

  private lay(id: number, { front, back }: PackArt): Lying {
    const shelf = new ShelfPack(this.root, this.wrinkle, front, back);
    return { id, shelf, shadow: new Shadow(shelf) };
  }

  private clear({ shelf, shadow }: Pick<Lying, 'shelf' | 'shadow'>) {
    if (this.returning === shelf) this.returning = undefined;
    shadow.dispose();
    shelf.dispose();
  }

  /** Puts out the packs of a pile. Those among the arrivals fly onto it. */
  private stack(pile: Pile, art: HomeArt, arrivals: WaitingPack[]) {
    const lying = pile.top, placed: number[] = [];
    pile.top = pile.packs.slice(-PILE).map((p, i) => {
      const { front, back } = art.packs.get(designOf(p))!, there = lying.find(({ id }) => id === p.id);
      there?.shelf.setArt(front, back);
      if (there) return there;
      placed.push(i);
      return this.lay(p.id, { front, back });
    });
    for (const i of placed) {
      const { id, shelf } = pile.top[i], flies = arrivals.some((p) => p.id === id);
      // Otherwise it was there already, below the ones that could be seen.
      this.aimPile(pile, i, flies ? this.layout.exit : undefined);
      shelf.snap();
    }
    for (const l of lying) if (!pile.top.includes(l)) this.clear(l);
  }

  /** Says what to do, or what went wrong. */
  tell() {
    const { ui, session } = this;
    if (this.away || !this.info) return;
    if (this.isBusy) ui.say('');
    else if (session.trouble) ui.say(session.trouble);
    else if (this.waiting.length + this.halfOpen.length > 0) ui.say('Drag a pack onto the Poké Ball');
    else ui.say('');
  }

  // Taking packs and giving them to the ball.

  private isOn(at: Vector3, { x, y, s }: Place, dx = 0) {
    return Math.abs(at.x - x - dx) < (PACK_W * s) / 2 + 0.3 && Math.abs(at.y - y) < (PACK_H * s) / 2 + 0.4;
  }

  /** What is under a point: a pile, or the place of a half-open pack. */
  private find(at: Vector3): Pile | number | undefined {
    const pile = this.piles.find(({ top }, i) => top.length > 0 && this.isOn(at, this.layout.piles[i]));
    if (pile) return pile;
    const i = this.torn.findIndex((_, i) => this.isOn(at, this.layout.halfOpen, this.fan(i)));
    return i < 0 ? undefined : i;
  }

  /** Takes the pack on top. */
  private takeWaiting(pile: Pile | undefined): Taken | undefined {
    if (!this.canTake) return undefined;
    const lying = pile?.top.pop();
    return lying && this.take({ ...lying, choice: { kind: 'waiting', id: lying.id } });
  }

  private takeHalfOpen(i: number): Taken | undefined {
    if (!this.canTake) return undefined;
    const [torn] = this.torn.splice(i, 1);
    return torn && this.take({ ...torn, choice: { kind: 'half-open', id: torn.id } });
  }

  private get canTake() {
    return !this.away && !this.taken && !!this.info && Math.hypot(this.root.position.x, this.root.position.y) < 1;
  }

  private take(taken: Taken) {
    this.taken = taken;
    if (this.returning === taken.shelf) this.returning = undefined;
    taken.shelf.pack.hasBack = true;
    this.session.clearTrouble();
    taken.shelf.order = -10;
    this.refresh();
    return taken;
  }

  private takeAt(at: Vector3) {
    const found = this.find(at);
    if (found === undefined) return undefined;
    return typeof found === 'number' ? this.takeHalfOpen(found) : this.takeWaiting(found);
  }

  private place(taken: Taken | undefined) {
    if (!taken) return;
    this.catcher.take(taken.shelf);
    this.refresh();
    this.onChosen(taken.choice);
  }

  private putBack() {
    const { taken } = this;
    this.catcher.letGo(taken?.shelf);
    if (!taken) return;
    this.taken = undefined;
    const { shelf, shadow, choice } = taken, pack = { id: choice.id, shelf, shadow };
    shelf.rate = 9;
    this.returning = shelf;
    if (choice.kind === 'waiting') {
      const known = this.info?.waiting.find(({ id }) => id === choice.id), pile = known && this.piles.find(({ set }) => set.id === known.set.id);
      if (pile) pile.top.push(pack);
      else this.clear(pack);
    } else if (this.info?.halfOpen.some((o) => o.id === choice.id)) this.torn.unshift(pack);
    else this.clear(pack);
    this.refresh();
  }

  /** Scrolls to a pile, or past the last one to the half-open packs. */
  private reveal(i: number) {
    const { piles, halfOpen, overflow } = this.layout;
    if (overflow) this.scroll.goTo(this.scroll.x + (piles[i] ?? halfOpen).x);
  }

  wheel(dx: number) {
    if (this.canTake) this.scroll.push(dx / this.world.view.px);
  }

  tap(x: number, y: number) {
    if (this.isBusy) return this.skip();
    if (this.stopped) return;
    this.place(this.takeAt(this.world.at(x, y)));
  }

  hover(at?: Vector3) {
    const found = at && this.canTake ? this.find(at) : undefined;
    this.hovered = typeof found === 'number' ? 'half-open' : found;
    return found !== undefined ? 'grab' : undefined;
  }

  hold(at: Vector3): Hold | undefined {
    const { scroll, layout: { overflow, piles: [{ y, s }] } } = this;
    this.stopped = false;
    if (!overflow || !this.canTake) {
      const taken = this.takeAt(at);
      return taken && this.carry(taken, at);
    }
    if (Math.abs(at.y - y) > (PACK_H * s) / 2 + 0.4) return undefined;

    // Upwards takes a pack, and sideways scrolls.
    this.stopped = Math.abs(scroll.speed) > 2;
    scroll.grab();
    let carried: Hold | undefined, scrolls = false;
    return {
      move: (press, now) => {
        if (!carried && !scrolls) {
          if (Math.hypot(press.dx, press.dy) < 10) return;
          const taken = -press.dy > Math.abs(press.dx) * 0.8 ? this.takeAt(at) : undefined;
          if (taken) carried = this.carry(taken, at);
          scrolls = !taken;
        }
        if (carried) carried.move(press, now);
        else scroll.drag(press.dx / this.world.view.px);
      },
      release: (cancelled) => {
        scroll.release();
        carried?.release(cancelled);
      },
    };
  }

  /** The pack follows the finger, and the ball takes it if it's let go there. */
  private carry(taken: Taken, at: Vector3): Hold {
    const { to } = taken.shelf, { group } = taken.shelf.pack, { ball } = this.layout;
    const grip = { x: group.position.x - at.x, y: group.position.y - at.y }, start = group.scale.x;
    taken.shelf.rate = 22;
    // Changing the tab puts the pack back, also while a finger is still down.
    const isOver = () => this.taken !== taken;
    const move = (_: Press | undefined, now: Vector3) => {
      if (isOver()) return;
      const x = now.x + grip.x, y = now.y + grip.y;
      const near = this.catcher.near = this.catcher.nearness(x, y);
      // It swings behind the finger.
      Object.assign(to, {
        x, y, z: HELD, s: start + (ball.s - start) * Math.max(0.35, near),
        rx: clamp((y - group.position.y) * -0.12, -0.5, 0.5),
        ry: clamp((x - group.position.x) * 0.16, -0.6, 0.6),
        rz: clamp((x - group.position.x) * -0.06, -0.3, 0.3),
      });
    };
    move(undefined, at);
    return {
      move,
      release: (cancelled) => {
        if (isOver()) return;
        if (!cancelled && this.catcher.takes) this.place(taken);
        else this.putBack();
      },
    };
  }

  // Where everything lies.

  private fan(i: number) {
    return (i - (this.torn.length - 1) / 2) * PACK_W * this.layout.halfOpen.s * FAN;
  }

  private layOut(): HomeLayout {
    const layout = layOutHome(this.world.view, this.piles.length, this.torn.length > 0 || this.taken?.choice.kind === 'half-open', this.ui.tabs.height, this.ui.edges.side);
    this.scroll.bound(0, layout.overflow, 0);
    const scrolled = (p: Place) => ({ ...p, x: p.x - this.scroll.x });
    return { ...layout, piles: layout.piles.map(scrolled), halfOpen: scrolled(layout.halfOpen) };
  }

  /** out is how far it is from its place. */
  private aimPile(pile: Pile, i: number, out = { x: 0, y: 0 }) {
    const at = this.layout.piles[this.piles.indexOf(pile)], { lean } = this.world, above = pile.top.length - 1 - i;
    if (!at) return;
    const { x, y, s } = at;
    // Every pack lies a little differently, but always in the same way.
    const seed = Math.sin((i + 1 + this.piles.indexOf(pile) * 5) * 91.7) * 43758.5, tilt = seed - Math.floor(seed) - 0.5;
    const lift = above === 0 && this.hovered === pile ? 0.25 : 0;
    Object.assign(pile.top[i].shelf.to, {
      x: x + (tilt * 0.35 - above * 0.3 + 0.2) * s + out.x, y: y + (above * 0.34 - 0.3) * s + lift + out.y, z: TABLE + (0.5 + i) * THICK * s + lift,
      rx: lean.x * 0.25, ry: lean.y * 0.25, rz: tilt * 0.11, s,
    });
  }

  private aimTorn(shelf: ShelfPack, i: number, count: number) {
    const { halfOpen: { x, y, s } } = this.layout, { lean } = this.world;
    const lift = i === 0 && this.hovered === 'half-open' ? 0.25 : 0;
    Object.assign(shelf.to, {
      x: x + this.fan(i), y: y + i * 0.5 * s + lift, z: TABLE + (count - 0.5 - i) * 1.5 * s + lift,
      rx: lean.x * 0.25, ry: lean.y * 0.25, rz: -0.05 - i * 0.07, s: s * (1 - i * 0.05),
    });
  }

  /** Slides the table to where it belongs. */
  private slide(dt: number) {
    const { root: { position: at }, away, world: { view } } = this, k = isCalm() ? 1 : ease(7.5, dt);
    at.x += ((away?.x ?? 0) * view.w - at.x) * k;
    at.y += ((away?.y ?? 0) * view.h - at.y) * k;
    this.ui.home.slide(at.x, at.y, view);
    this.root.visible = Math.abs(at.x) < HIDDEN * view.w && Math.abs(at.y) < HIDDEN * view.h;
    // The table covers the backdrop once it's there.
    this.world.backdrop.mesh.visible = !!away || Math.hypot(at.x, at.y) > 0.05;
  }

  step(dt: number) {
    const { world, taken, catcher, scroll, root } = this, { lean, view } = world;
    this.slide(dt);
    // As if the player looked past the packs.
    root.rotation.y += (lean.y * -0.05 - root.rotation.y) * ease(6, dt);
    root.rotation.x += (lean.x * -0.03 - root.rotation.x) * ease(6, dt);
    const before = scroll.x;
    scroll.step(dt);
    const scrolled = scroll.x - before;
    this.layout = this.layOut();
    catcher.place(view, this.layout);
    const edge = view.w / 2 + PACK_W * this.layout.piles[0].s;
    this.aimAll();
    for (const { shelf, shadow } of [...this.piles.flatMap(({ top }) => top), ...this.torn]) {
      const { group } = shelf.pack;
      // They stay under the finger, and only glide when their places change.
      group.position.x -= scrolled;
      shelf.step(dt);
      group.visible = Math.abs(group.position.x) < edge;
      shelf.pack.hasBack = shelf.isTorn;
      shadow.lift(clamp((group.position.z - shelf.to.z) / HELD, 0, 1));
    }
    if (this.returning?.isThere) this.returning = undefined;
    catcher.step(dt, (dark) => this.ui.home.dim(dark), taken?.shelf);
    if (taken) {
      taken.shelf.step(dt);
      taken.shadow.lift(clamp((taken.shelf.pack.group.position.z - TABLE) / HELD, 0, 1), catcher.shade);
    }
    if (!this.away) this.ui.home.arrange(this.layout, view);
    if (catcher.isLetOut) this.letOut();
    else if (catcher.isOver) this.onCaught?.();
  }

  private letOut() {
    this.putBack();
    this.onLetOut?.();
  }
}
