import * as THREE from 'three';
import { designOf, type FrontPack, type HomeInfo, type Lane, type SetInfo, type WaitingPack } from '../api.ts';
import { isCalm } from '../calm.ts';
import { Spring, clamp, ease, smooth } from '../easing.ts';
import type { Press } from '../gestures.ts';
import type { PackArt } from '../gl/art.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';
import { AWAY, MIDDLE } from '../home/layout.ts';
import { ShelfPack } from '../home/shelf-pack.ts';
import type { Hold, Phase } from '../opening/phase.ts';
import type { World } from '../opening/world.ts';
import type { Session } from '../session.ts';
import type { Ui } from '../ui.ts';
import { welcome } from './arrivals.ts';
import { comingAfter, inWords } from './coming.ts';
import { Hanger } from './hanger.ts';
import { NEAR_Z, TAG_ROOM, layOutStore, type StoreLayout } from './layout.ts';
import { Peg, Wall, type Label } from './rack.ts';
import { Scroll } from '../scroll.ts';
import { STEP, Shade, Stock } from './stock.ts';

/** A pack hangs from the crimp at its top. */
const HANG = PACK_H / 2 - 0.3;
/** Seconds between a pack that was taken and the next one. */
const NEXT = 0.45;

/**
 * How much of the way back is still out of view. The wall is wider than the screen, so its edge
 * is out of view after about 1.5 widths. Going further, to AWAY, keeps it fast until then.
 */
const HIDDEN = 0.1;

/** A place on the wall. */
type Spot = {
  set: SetInfo;
  peg: Peg;
  /** What hangs on the peg behind the pack in front, or instead of packs if the set is still to come. */
  on: Stock | Hanger;
  /** The pack in front. */
  front?: Required<Lane>;
  shelf?: ShelfPack;
  /** Fades as the pack comes to the front. */
  shade?: Shade;
  /** How far the pack swings. Every peg has its own beat. */
  swing: Spring;
  /** Seconds until the next pack comes, once one was taken. */
  wait?: number;
  /** How much of the price tag is there. It makes way for the words while its pack is near. */
  tag: number;
};

/** The pack that the player looks at, off its peg. */
type Near = { spot: Spot; yaw: Spring; pitch: Spring; held: boolean };

type Falling = { group: THREE.Object3D; dispose: () => void; vy: number; spin: number };

/** The seconds from when a set arrives: its hanger drops, and its gift comes in and lands on the peg. It hangs there until it's taken, and stirs now and then. */
const HANGER_SHAKES = 0.7, HANGER_DROPS = 1.15, GIFT_COMES = 1.55, GIFT_LANDS = 2.5, STIR = 3;

/** A set that is unlocked while the player looks on. */
type Arrival = { spot: Spot; art: PackArt; time: number; done: (isSeen: boolean) => void };

/** The store: a wall of pegs to walk along, with a pack in front on each. */
export class StorePhase implements Phase {
  readonly turnsFreely = false;
  private world: World;
  private ui: Ui;
  private wrinkle: THREE.Texture;
  private session: Pick<Session, 'trouble' | 'clearTrouble' | 'canPay'>;

  /** Everything there is, so that it can be tilted and moved off the screen together. */
  private root = new THREE.Group();
  /** What scrolls. */
  private rack = new THREE.Group();
  private wall = new Wall();
  /** Darkens the wall behind the pack that the player looks at. */
  private shade = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ color: 0x02080a, transparent: true, opacity: 0, depthWrite: false }));
  private spots: Spot[] = [];
  private falling: Falling[] = [];
  private near?: Near;
  private arrival?: Arrival;
  private hovered?: Spot;
  private scroll = new Scroll();
  private layout: StoreLayout;
  private info?: HomeInfo;
  private art?: Map<string, PackArt>;
  private away = true;
  /** 0 is off the screen, 1 is here. */
  private shown = 0;
  private speed = 0;

  constructor(world: World, ui: Ui, wrinkle: THREE.Texture, session: Pick<Session, 'trouble' | 'clearTrouble' | 'canPay'>) {
    this.world = world;
    this.ui = ui;
    this.wrinkle = wrinkle;
    this.session = session;
    this.layout = this.layOut();
    this.shade.renderOrder = 15;
    this.root.add(this.wall.mesh, this.rack, this.shade);
    this.root.visible = false;
    world.scene.add(this.root);
    ui.store.onPick = (i) => this.pick(this.spots[i]);
    ui.store.onFocus = (i) => this.scroll.goTo(this.at(this.spots[i]).x);
    ui.store.onEscape = () => this.putBack();
  }

  /** The pack that the player looks at. Its purchase is from the same news as what hangs here, not from newer ones. */
  get frontPack(): FrontPack | undefined {
    const front = this.near?.spot.front;
    return front && this.info && { set: front.set, wrapper: front.wrapper, purchase: this.info.store.nextPurchase };
  }

  /** The player looks at no pack and at no back of a hanger, and no set is arriving. */
  get isQuiet() {
    return !this.near && !this.arrival && !this.spots.some(({ on }) => on instanceof Hanger && on.showsBack);
  }

  enter() {
    this.away = false;
    this.ui.title('');
    this.ui.store.root.hidden = false;
    this.tell();
  }

  leave() {
    this.putBack();
    this.endArrival();
    for (const { on } of this.spots) if (on instanceof Hanger && on.showsBack) on.turn(1);
    this.away = true;
    this.ui.store.root.hidden = true;
  }

  show(info: HomeInfo, art: Map<string, PackArt>) {
    this.info = info;
    this.art = art;
    this.hangPegs(info);
    for (const spot of this.spots) {
      const lane = info.store.lanes.find((l) => l.set.id === spot.set.id);
      if (!lane) continue;
      if (spot.on instanceof Hanger) this.openLane(spot, spot.on);
      const { wrapper } = lane, front = wrapper && { ...lane, wrapper }, pictures = front && art.get(designOf(front));
      // Another device took it, or a purchase worked whose answer was lost.
      const isGone = spot.front?.lastPurchase !== lane.lastPurchase;
      if (spot.shelf && isGone) this.drop(spot);
      if (spot.shelf && pictures) spot.shelf.setArt(pictures.front, pictures.back);
      if (!spot.shelf) spot.front = front;
    }
    this.refresh();
  }

  /** The pack is the player's, wherever it is by now. */
  sold({ set, purchase }: FrontPack) {
    const { info } = this, spot = this.spots.find((s) => s.set.id === set.id);
    // News from the server may have been faster, and then the next pack hangs there.
    if (!info || !spot?.front || spot.front.lastPurchase >= purchase) return;
    this.info = { ...info, store: { ...info.store, nextPurchase: purchase + 1 } };
    navigator.vibrate?.([10, 40, 16]);
    this.drop(spot);
    this.refresh();
  }

  /** Every set keeps its peg when it is unlocked, so they are only made anew if the server has one that this page doesn't know. */
  private hangPegs(info: HomeInfo) {
    const { store } = info, coming = comingAfter(info), sets = [...store.lanes, ...coming].map(({ set }) => set);
    if (sets.map(({ id }) => id).join() === this.spots.map(({ set }) => set.id).join()) {
      for (const { set, condition } of coming) {
        const on = this.spots.find((s) => s.set.id === set.id)?.on;
        if (on instanceof Hanger) on.update(condition);
      }
      return;
    }
    this.putBack();
    this.endArrival();
    for (const { peg, on, shelf, shade } of this.spots) {
      peg.dispose();
      shade?.dispose();
      shelf?.dispose();
      if (on instanceof Hanger) on.dispose();
    }
    this.spots = sets.map((set, i) => {
      const condition = coming.find((c) => c.set.id === set.id)?.condition;
      const on = condition ? new Hanger(i - 1, condition) : new Stock(), peg = new Peg(set.name, on.group, condition ? 'coming' : store.coinPrice);
      this.rack.add(peg.group);
      return { set, peg, on, swing: new Spring(0, 0, 4.6 + Math.random() * 1.1, 0.13), tag: 1 };
    });
  }

  // How a set arrives.

  /** The hanger drops off its peg, and packs take its place. */
  private openLane(spot: Spot, hanger: Hanger, label: Label = this.info!.store.coinPrice, wait = NEXT) {
    this.rack.attach(hanger.group);
    this.falling.push({ group: hanger.group, dispose: () => hanger.dispose(), vy: 5, spin: (Math.random() < 0.5 ? 1 : -1) * 0.7 });
    const stock = new Stock(wait);
    spot.on = stock;
    spot.wait = wait + NEXT;
    spot.peg.group.add(stock.group);
    spot.peg.relabel(label);
  }

  /**
   * Shows how a set arrives: its hanger drops off, and its first pack swings onto the peg. Resolves once the player
   * took that or left: to false if that was before the hanger dropped, so that the set can arrive again. show must follow.
   */
  receive({ set }: WaitingPack, art: PackArt) {
    const spot = this.spots.find((s) => s.set.id === set.id);
    if (!(spot?.on instanceof Hanger) || this.away) return Promise.resolve(!this.away);
    this.endArrival();
    this.putBack();
    return new Promise<boolean>((done) => { this.arrival = { spot, art, time: 0, done }; });
  }

  private endArrival() {
    const { arrival } = this;
    if (!arrival) return;
    const { spot } = arrival;
    this.arrival = undefined;
    if (spot.on instanceof Stock) spot.peg.relabel(this.info!.store.coinPrice);
    if (spot.shelf) this.drop(spot);
    this.tell();
    arrival.done(arrival.time >= HANGER_DROPS);
  }

  private stepArrival(arrival: Arrival, dt: number) {
    const { spot, art, time: before } = arrival, { on } = spot;
    // The store slides in first, and walks up to the peg.
    if (before === 0) this.scroll.goTo(this.at(spot).x);
    if (this.shown < 0.98) return;
    const now = arrival.time += isCalm() ? GIFT_LANDS + dt : dt, passes = (at: number) => before < at && now >= at;
    const push = (v: number) => { if (!isCalm()) spot.swing.v += v; };
    if (passes(HANGER_SHAKES)) {
      push(1.5);
      navigator.vibrate?.(8);
    }
    if (passes(HANGER_DROPS) && on instanceof Hanger) {
      this.openLane(spot, on, 'gift', isCalm() ? 0 : GIFT_LANDS - HANGER_DROPS);
      this.tell();
    }
    if (passes(GIFT_COMES)) {
      spot.shelf = new ShelfPack(this.rack, this.wrinkle, art.front, art.back);
      spot.shelf.order = 10;
      this.aimHanging(spot);
      spot.shelf.snap();
    }
    if (passes(GIFT_LANDS) && spot.shelf) {
      spot.shelf.order = 0;
      spot.shelf.rate = 24;
      push(1.7);
      navigator.vibrate?.([10, 40, 16]);
      this.refresh();
    }
    if (now > GIFT_LANDS + STIR && Math.floor(now / STIR) > Math.floor(before / STIR)) push(0.9);
  }

  /** Whether the gift hangs on this peg, for the player to take. */
  private isGift(spot: Spot | undefined) {
    return !!spot && this.arrival?.spot === spot && this.arrival.time >= GIFT_LANDS;
  }

  private takeGift(withKeys = false) {
    const { spot } = this.arrival!;
    navigator.vibrate?.([10, 40, 16]);
    this.endArrival();
    this.refresh();
    if (withKeys) this.ui.announce(`The ${spot.set.name} pack is under Packs`);
  }

  /** Brings the gift down from above, as if in a hand, and back over the tip of its peg. */
  private carryIn({ spot: { shelf } }: Arrival, part: number) {
    const { s } = this.layout, { to } = shelf!, left = (1 - part) ** 2.4;
    to.x += left * 5 * s;
    to.y += left * (this.world.view.h * 0.75) + smooth(0, 0.25, 1 - part) * 0.5 * s;
    to.z += smooth(0, 0.4, 1 - part) * 3.4 * s;
    to.rz -= left * 0.5;
    to.ry += left * 0.9;
    shelf!.snap();
  }

  private refresh() {
    const { ui, info } = this;
    if (!info || this.away) return;
    ui.store.list(this.spots.map(({ set, on, front, shelf }) => {
      if (on instanceof Hanger) return `${set.name}, coming soon. Turn it over`;
      if (this.arrival?.spot.set === set) return shelf && `Take the ${set.name} gift pack`;
      return front && shelf && `Look at the ${set.name} pack with ${front.wrapper.name}. 1 ticket or ${info.store.coinPrice} coins`;
    }));
    ui.store.offer(this.near && info);
    this.tell();
  }

  /** Says what to do, or what went wrong. A set's banner makes way for that. */
  tell() {
    if (this.away || !this.info) return;
    const { arrival, ui } = this, text = this.session.trouble || (this.near ? 'Tap to put it back' : '');
    ui.say(text);
    ui.store.banner(!text && arrival && arrival.time >= HANGER_DROPS ? welcome(arrival.spot.set.name) : []);
  }

  // Taking packs off their pegs and putting them back.

  /** With the keyboard or a screen reader. */
  private pick(spot: Spot) {
    if (this.isGift(spot)) return this.takeGift(true);
    if (!(spot.on instanceof Hanger)) return this.lookAt(spot, true);
    this.turnHanger(spot, spot.on, 1);
    const condition = this.info && comingAfter(this.info).find(({ set }) => set.id === spot.set.id)?.condition;
    if (condition && spot.on.showsBack) this.ui.announce(inWords(condition));
  }

  private turnHanger(spot: Spot, hanger: Hanger, dir: 1 | -1) {
    navigator.vibrate?.(8);
    hanger.turn(dir);
    spot.swing.v += 0.3 * dir;
  }

  private lookAt(spot: Spot | undefined, withKeys = false) {
    if (!spot?.shelf || !spot.front || this.near || this.away) return;
    this.session.clearTrouble();
    // Turned as it hangs, so that it doesn't jump.
    const { rotation } = spot.shelf.pack.group;
    this.near = { spot, yaw: new Spring(rotation.y, 0, 7, 0.72), pitch: new Spring(rotation.x, 0, 7, 0.72), held: false };
    this.near.yaw.v = 2.2;
    spot.shelf.rate = 7;
    spot.shelf.order = 20;
    this.hovered = undefined;
    navigator.vibrate?.(8);
    this.refresh();
    if (withKeys) this.ui.store.focusOffer();
  }

  private putBack() {
    const { near } = this;
    if (!near) return;
    this.near = undefined;
    const { shelf, swing } = near.spot;
    if (shelf) {
      shelf.rate = 7;
      shelf.order = 0;
    }
    swing.v += 0.5;
    this.session.clearTrouble();
    this.refresh();
    this.ui.store.focusPeg(this.spots.indexOf(near.spot));
  }

  /** The pack in front leaves the store, and makes room for the next. */
  private drop(spot: Spot) {
    if (this.near?.spot === spot) this.near = undefined;
    spot.shade?.dispose();
    spot.shade = undefined;
    const { shelf } = spot;
    if (shelf) this.falling.push({ group: shelf.pack.group, dispose: () => shelf.dispose(), vy: 7, spin: (Math.random() - 0.5) * 0.9 });
    spot.shelf = undefined;
    spot.front = undefined;
    spot.wait = NEXT;
  }

  /** The next pack comes forward out of the shade. The first ones hang there already. */
  private bringNext(spot: Spot) {
    const pictures = spot.front && this.art?.get(designOf(spot.front));
    if (!pictures) return;
    const { s } = this.layout, shelf = new ShelfPack(this.rack, this.wrinkle, pictures.front, pictures.back);
    shelf.order = 0;
    spot.shelf = shelf;
    this.aimHanging(spot);
    shelf.snap();
    if (spot.wait === undefined) spot.swing.v += (Math.random() - 0.5) * 0.35;
    else {
      const { group } = shelf.pack;
      group.position.z = -STEP * s;
      shelf.rate = 4.5;
      spot.shade = new Shade();
      group.add(spot.shade.mesh);
      if (spot.on instanceof Stock) spot.on.moveUp();
      spot.swing.v += Math.random() < 0.5 ? 0.6 : -0.6;
    }
    const isNext = spot.wait !== undefined;
    spot.wait = undefined;
    this.refresh();
    // The button that the keyboard was on went away with the pack before it.
    if (isNext && !this.near) this.ui.store.focusPeg(this.spots.indexOf(spot));
  }

  private at(spot: Spot) {
    const { rows, pitch, pegs } = this.layout, i = this.spots.indexOf(spot);
    return { x: Math.floor(i / rows) * pitch, y: pegs[i % rows] };
  }

  private find(at: THREE.Vector3) {
    const { s, pitch } = this.layout, x = at.x + this.scroll.x;
    return this.spots.find((spot) => {
      const peg = this.at(spot);
      return Math.abs(x - peg.x) < pitch / 2 && at.y < peg.y + TAG_ROOM * s && at.y > peg.y - PACK_H * s - 0.2;
    });
  }

  tap(x: number, y: number) {
    if (this.near) return this.putBack();
    const at = this.world.at(x, y), spot = this.find(at);
    if (this.isGift(spot)) return this.takeGift();
    if (!(spot?.on instanceof Hanger)) return this.lookAt(spot);
    this.turnHanger(spot, spot.on, at.x + this.scroll.x < this.at(spot).x ? 1 : -1);
  }

  hover(at?: THREE.Vector3) {
    this.hovered = !at || this.near ? undefined : this.find(at);
    return this.near ? 'grab' : this.hovered && 'pointer';
  }

  wheel(dx: number) {
    if (!this.near) this.scroll.push(dx / this.world.view.px);
  }

  hold(): Hold {
    const { near, session } = this;
    if (session.trouble) {
      session.clearTrouble();
      this.tell();
    }
    if (near) return this.turn(near);
    this.scroll.grab();
    return {
      move: (press) => this.scroll.drag(press.dx / this.world.view.px),
      release: () => this.scroll.release(),
    };
  }

  /** The pack follows the finger round, and comes to rest on its front or its back. */
  private turn(near: Near): Hold {
    const { yaw, pitch } = near, from = yaw.x;
    near.held = true;
    return {
      move: (press: Press) => {
        yaw.to = from + press.dx * 0.0115;
        pitch.to = clamp(press.dy * 0.006, -0.7, 0.7);
      },
      release: () => {
        near.held = false;
        yaw.to = Math.round((yaw.x + yaw.v * 0.16) / Math.PI) * Math.PI;
        pitch.to = 0;
      },
    };
  }

  // Where everything is.

  private layOut() {
    return layOutStore(this.world.view, Math.max(1, this.spots.length), this.ui.tabs.height);
  }

  private aimHanging(spot: Spot) {
    const { s } = this.layout, { x, y } = this.at(spot), a = spot.swing.x, lift = this.hovered === spot ? 0.35 : 0;
    Object.assign(spot.shelf!.to, {
      x: x + Math.sin(a) * HANG * s, y: y - Math.cos(a) * HANG * s, z: lift * s,
      rx: 0.02 + lift * 0.1, ry: a * 0.9 + Math.sin(this.world.time * 0.7 + x) * 0.02, rz: a, s: s * (1 + lift * 0.05),
    });
  }

  private stepNear(near: Near, dt: number) {
    const { spot: { shelf }, yaw, pitch } = near, { near: place } = this.layout, { lean, time } = this.world;
    if (!shelf) return;
    Object.assign(shelf.to, { x: this.scroll.x + place.x, y: place.y + Math.sin(time * 1.3) * 0.06, z: NEAR_Z, s: place.s });
    shelf.rate += (11 - shelf.rate) * ease(3, dt);
    shelf.step(dt);
    // While it's held, the finger alone turns it.
    const free = near.held ? 0 : 1;
    shelf.pack.group.rotation.set(pitch.step(dt) + lean.x * 0.5 * free, yaw.step(dt) + lean.y * 0.5 * free + Math.sin(time * 0.9) * 0.03, Math.sin(time * 0.7) * 0.012);
  }

  private stepSpot(spot: Spot, dt: number, push: number) {
    const { peg, swing } = spot, { s } = this.layout, { x, y } = this.at(spot);
    swing.v += push;
    swing.step(dt);
    peg.group.position.set(x, y, 0);
    peg.group.scale.setScalar(s);
    if (!spot.shelf) {
      if (spot.wait) spot.wait = Math.max(0, spot.wait - dt);
      if (!spot.wait && spot.front) this.bringNext(spot);
    }
    const { shelf } = spot, hangs = !!shelf && this.near?.spot !== spot;
    if (hangs) {
      this.aimHanging(spot);
      const { arrival } = this, part = arrival?.spot === spot ? (arrival.time - GIFT_COMES) / (GIFT_LANDS - GIFT_COMES) : 1;
      if (arrival && part < 1) this.carryIn(arrival, part);
      shelf.rate += (24 - shelf.rate) * ease(1.6, dt);
      shelf.step(dt);
    }
    // Packs are detailed meshes, so only those on the screen are drawn.
    const edge = this.world.view.w / 2 + PACK_W * s, isSeen = Math.abs(x - this.scroll.x) < edge;
    peg.group.visible = isSeen;
    if (shelf) shelf.pack.group.visible = isSeen || !hangs;
    spot.tag += ((this.near?.spot === spot ? 0 : 1) - spot.tag) * ease(9, dt);
    spot.on.step(dt, swing.x);
    if (spot.shade?.step(dt)) {
      spot.shade.dispose();
      spot.shade = undefined;
    }
    peg.step(dt, swing.x, spot.tag, spot.on instanceof Stock && !spot.on.isThere);
  }

  step(dt: number) {
    const { world, near, scroll, root, rack, shade } = this, { view, lean } = world;
    const to = this.away ? 0 : 1;
    this.shown = isCalm() ? to : this.shown + (to - this.shown) * ease(7.5, dt);
    root.visible = this.shown > HIDDEN;
    if (!root.visible) return;

    const { layout } = this;
    this.layout = this.layOut();
    scroll.bound(this.layout.min, this.layout.max, this.layout.rows === 1 ? this.layout.pitch : 0);
    scroll.step(dt);
    // What hangs lags behind when the wall speeds up.
    const push = clamp((scroll.speed - this.speed) * 0.05, -0.5, 0.5);
    this.speed = scroll.speed;
    if (this.arrival) this.stepArrival(this.arrival, dt);
    if (layout.s !== this.layout.s) for (const { shelf } of this.spots) if (shelf) shelf.rate = 24;

    root.position.x = (1 - this.shown) * view.w * AWAY;
    // It turns a little around the middle, as if the player looked past the packs.
    const turn = near ? 0 : 1;
    root.rotation.y += (lean.y * -0.07 * turn - root.rotation.y) * ease(6, dt);
    root.rotation.x += (lean.x * -0.04 * turn - root.rotation.x) * ease(6, dt);
    rack.position.x = -scroll.x;
    this.wall.place(view, this.layout, scroll.x, MIDDLE);

    for (const spot of this.spots) this.stepSpot(spot, dt, push);
    if (near) this.stepNear(near, dt);
    this.stepFalling(dt);

    shade.position.set(0, MIDDLE, 2.2);
    shade.scale.set(view.w * 1.4, view.h * 1.4, 1);
    shade.material.opacity += ((near ? 0.62 : 0) - shade.material.opacity) * ease(near ? 7 : 5, dt);
    shade.visible = shade.material.opacity > 0.004;
    if (!this.away) this.ui.store.arrange(this.spots.map((spot) => ({ x: this.at(spot).x - scroll.x, y: this.at(spot).y })), this.layout.s, view);
  }

  private stepFalling(dt: number) {
    for (const f of this.falling) {
      const { group } = f;
      f.vy -= 62 * dt;
      group.position.y += f.vy * dt;
      group.rotation.z += f.spin * dt;
      group.rotation.x += 0.5 * dt;
    }
    this.falling = this.falling.filter(({ group, dispose }) => {
      const isGone = group.position.y < -this.world.view.h;
      if (isGone) dispose();
      return !isGone;
    });
  }
}
