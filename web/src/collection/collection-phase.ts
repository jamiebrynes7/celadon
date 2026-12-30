import * as THREE from 'three';
import type { BinderInfo, SetInfo, ShelvedSet } from '../api.ts';
import { isCalm } from '../calm.ts';
import { Spring, clamp, ease, smooth } from '../easing.ts';
import type { Art } from '../gl/art.ts';
import { AWAY, MIDDLE } from '../home/layout.ts';
import type { Hold, Phase } from '../opening/phase.ts';
import type { World } from '../opening/world.ts';
import type { Shelf } from '../session.ts';
import { setsAfter } from '../store/coming.ts';
import type { Ui } from '../ui.ts';
import { Binder } from './binder.ts';
import { BinderPages } from './binder-pages.ts';
import { Bookcase } from './bookcase.ts';
import { drawCover, drawSpine, drawTick } from './cover-art.ts';
import { HeldCard, type Lying } from './held-card.ts';
import { PageMesh } from './leaf-mesh.ts';
import { lastPage, rememberPage } from './last-page.ts';
import { BELOW, BOARD, COVER_H, COVER_W, PAGE_H, PAGE_W, SPINE, VEIL_Z, layOutBinder, layOutShelf, pocketAt, pocketUnder, type BinderLayout, type ShelfLayout } from './layout.ts';
import { PER_PAGE } from './pages.ts';
import { loadPicture } from './picture.ts';
import { pulls } from './pulls.ts';
import { Wheel } from './wheel.ts';

/** The colour of a binder that can't be opened. */
const GREY = '#7d858c';
/** Seconds from the shelf to the open pages, and back. */
const OPENING = 1.75, CLOSING = 1.35;
/** How far the bookcase moves back while a binder is open, in world units. */
const RECEDE = 9;
/** How much of the shelf's way back is still out of view. */
const HIDDEN = 0.1;

/** How far a binder comes closer under the mouse, in world units, and how far above it its progress is, in its own size. */
const LIFT = 0.45, OVER = 0.75;

/** How large the tick over a complete binder is, in the binder's own size. */
const TICK_SIZE = 4;

/** A binder on the shelf. */
type Spot = {
  set: SetInfo;
  /** What the server says of it. It's missing for a set that it doesn't have. */
  shelved?: ShelvedSet;
  binder: Binder;
  /** What its pictures were drawn from. */
  drawn: string;
  /** Whether one of them didn't load. */
  isPartial: boolean;
  /** How far it rocks to one side, after a tap on a binder that stays. */
  rock: Spring;
  lift: number;
  /** Stands over it once it's complete, unless its progress is there. */
  tick: THREE.Mesh;
};

/** The binder that is off the shelf. */
type Open = {
  spot: Spot;
  info: BinderInfo;
  pages: BinderPages;
  /** From 0, on the shelf, to 1, open. */
  t: number;
  isClosing: boolean;
};

const isComplete = ({ shelved }: Spot) => !!shelved?.canOpen && shelved.owned === shelved.cards;
const canOpen = ({ shelved }: Spot) => !!shelved?.canOpen;

/** The Collection tab: a shelf with a binder per set, and one of them open. */
export class CollectionPhase implements Phase {
  private world: World;
  private ui: Ui;
  private art: Art;

  /** Everything there is, so that it can be tilted and moved off the screen together. */
  private root = new THREE.Group();
  /** What stays behind when a binder is taken off the shelf. */
  private behind = new THREE.Group();
  private bookcase = new Bookcase();
  /** Darkens the bookcase behind the open binder. */
  private shade = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ color: 0x02080a, transparent: true, opacity: 0, depthWrite: false }));
  /** Darkens everything behind a card that is held up. */
  private veil = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ color: 0x010406, transparent: true, opacity: 0, depthWrite: false }));
  /** How much the binder leans along with the phone or the mouse. It lies still behind a card that is held up, or it would come through the veil. */
  private sway = 1;
  private tickLook = new THREE.MeshBasicMaterial({ map: drawTick(), transparent: true, depthWrite: false });
  private tickShape = new THREE.PlaneGeometry(TICK_SIZE, TICK_SIZE);
  private spots: Spot[] = [];
  private shelf?: Shelf;
  private open?: Open;
  private held?: HeldCard;
  /** Cards on their way back into their pockets. */
  private returning: HeldCard[] = [];
  /** Counts the cards that were asked for, because one is only there once its picture is. */
  private asked = 0;
  /** Which of them is loading, if one is. */
  private loading?: number;
  private hovered?: Spot;
  private wheel_ = new Wheel();
  private shelfLayout: ShelfLayout;
  private binderLayout: BinderLayout;
  private away = true;
  /** 0 is off the screen, 1 is here. */
  private shown = 0;

  constructor(world: World, ui: Ui, art: Art) {
    this.world = world;
    this.ui = ui;
    this.art = art;
    this.shelfLayout = layOutShelf(world.view, 1, ui.tabs.height);
    this.binderLayout = layOutBinder(world.view, ui.tabs.height);
    this.behind.add(this.bookcase.group);
    // After the prints on the binder, and the card's depth keeps it off the card.
    this.veil.renderOrder = 5;
    this.root.add(this.behind, this.shade, this.veil);
    this.root.visible = false;
    world.scene.add(this.root);

    const { collection } = ui;
    collection.onSpine = (i) => this.pick(this.spots[i]);
    collection.onPocket = (i) => void this.lookAt(this.pocketsShown[i]);
    collection.onTurn = (by) => this.turn(by);
    collection.onPutBack = () => this.putBack();
    collection.onClose = () => this.close();
    collection.onKey = (key) => this.press(key);
  }

  get turnsFreely() {
    return !!this.held;
  }

  /** The player holds up a card, or asked for one that is still loading. */
  get isLooking() {
    return !!this.held || this.loading === this.asked;
  }

  /** Every binder is on the shelf. */
  get isQuiet() {
    return !this.open;
  }

  enter() {
    this.away = false;
    this.ui.title('');
    this.ui.say('');
    this.ui.collection.root.hidden = false;
    this.refresh();
  }

  leave() {
    this.away = true;
    this.putBack();
    this.ui.collection.root.hidden = true;
    this.ui.collection.showClose(false);
  }

  /** Shows what there is now. An open binder stays open, and only the pages that changed are painted anew. */
  show(shelf: Shelf) {
    this.shelf = shelf;
    const sets: { set: SetInfo; shelved?: ShelvedSet }[] = [...shelf.sets.map((shelved) => ({ set: shelved, shelved })), ...setsAfter(shelf.sets).map((set) => ({ set }))];
    if (sets.map(({ set }) => set.id).join() !== this.spots.map(({ set }) => set.id).join()) this.stand(sets);
    this.spots.forEach((spot, i) => {
      spot.shelved = sets[i].shelved;
      void this.decorate(spot, shelf.symbols[spot.set.id]);
    });
    const { open } = this, info = open && shelf.binders.get(open.spot.set.id);
    if (open && info) {
      open.info = info;
      open.pages.update(info);
    }
    this.refresh();
  }

  /** The first use of a page's shader otherwise stalls the binder while it opens. */
  async warm() {
    const { world: { gl, camera, scene }, shelf, root } = this;
    for (const { foil } of shelf?.binders.values() ?? []) {
      // It stays, because Three.js drops a shader along with its last user.
      const { mesh } = new PageMesh(foil, 1, { value: new THREE.Vector2() });
      mesh.visible = false;
      root.add(mesh);
    }
    await gl.compileAsync(root, camera, scene);
  }

  private stand(sets: { set: SetInfo; shelved?: ShelvedSet }[]) {
    this.shut();
    for (const { binder, tick } of this.spots) {
      binder.dispose();
      this.behind.remove(tick);
    }
    this.spots = sets.map(({ set, shelved }) => {
      const binder = new Binder(shelved?.canOpen ? shelved.colour : GREY);
      const tick = new THREE.Mesh(this.tickShape, this.tickLook);
      tick.scale.setScalar(0);
      this.behind.add(binder.group, tick);
      return { set, shelved, binder, tick, drawn: '', isPartial: false, rock: new Spring(0, 0, 13, 0.16), lift: 0 };
    });
  }

  /** Icons and logos may come later. Until then a binder does without. */
  private async decorate(spot: Spot, symbolUrl?: string) {
    const { set, shelved, binder } = spot, isOn = canOpen(spot), key = JSON.stringify([isOn, symbolUrl, shelved?.logo]);
    if (spot.drawn === key && !spot.isPartial) return;
    const isFirst = !spot.drawn;
    spot.drawn = key;
    spot.isPartial = false;
    const paint = (symbol?: HTMLImageElement, logo?: HTMLImageElement) => {
      binder.setColour(isOn ? shelved!.colour : GREY);
      binder.setSpine(drawSpine({ name: set.name, symbol, isOn }));
      if (isOn) binder.setCover(drawCover(set.name, { logo, symbol }));
    };
    if (isFirst) paint();
    const [symbol, logo] = await Promise.all([loadPicture(symbolUrl), loadPicture(isOn ? shelved?.logo : undefined)]);
    if (spot.drawn !== key) return;
    if (symbol || logo || !isFirst) paint(symbol, logo);
    // The next news tries again.
    spot.isPartial = !!symbolUrl && !symbol || isOn && !!shelved?.logo && !logo;
  }

  /** Puts the words where they belong now. */
  private refresh() {
    const { ui, shelf, open } = this;
    if (this.away || !shelf) return;
    const isOpen = !!open && !open.isClosing;
    ui.collection.showClose(isOpen);
    ui.collection.list(this.spots.map(({ set, shelved }) => (shelved?.canOpen
      ? { label: `Open the ${set.name} binder. ${shelved.owned} of ${shelved.cards} cards${shelved.owned === shelved.cards ? '. Complete' : ''}`, isOn: true }
      : { label: `${set.name}. Coming soon`, isOn: false })), isOpen);
    ui.collection.showBinder(isOpen ? {
      owned: open.info.pockets.filter(({ owned }) => owned).length, pockets: open.info.pockets, showing: this.pocketsShown,
      hasBack: open.pages.turning.hasBack, hasMore: open.pages.turning.hasMore,
    } : undefined, !!this.held);
  }

  /** The pockets on the open pages, from the first. */
  private get pocketsShown() {
    const { open } = this;
    return open ? open.pages.showing.flatMap((page) => open.info.pockets.slice(page * PER_PAGE, (page + 1) * PER_PAGE).map((_, i) => page * PER_PAGE + i)) : [];
  }

  // Taking a binder off the shelf and putting it back.

  private pick(spot: Spot | undefined) {
    if (!spot || this.away || this.open) return;
    const info = this.shelf?.binders.get(spot.set.id);
    navigator.vibrate?.(8);
    if (!info) {
      spot.rock.v += spot.rock.x > 0 ? -4.2 : 4.2;
      if (!canOpen(spot)) this.ui.announce(`The ${spot.set.name} binder isn’t ready yet`);
      return;
    }
    this.hovered = undefined;
    this.root.add(spot.binder.group);
    this.open = { spot, info, pages: this.bind(spot, info, lastPage(spot.set.id)), t: isCalm() ? 1 : 0, isClosing: false };
    this.refresh();
    this.ui.collection.focusPocket(0);
  }

  private bind(spot: Spot, info: BinderInfo, page: number) {
    return new BinderPages(this.world, spot.binder.sheets, info, this.binderLayout.isSpread, page);
  }

  private close() {
    if (!this.open || this.open.isClosing) return;
    this.putBack();
    this.open.isClosing = true;
    // A page in the air would stay behind.
    this.open.pages.turning.settle();
    this.refresh();
    this.ui.collection.focusSpine(this.spots.indexOf(this.open.spot));
  }

  /** The binder is back on the shelf. */
  private shut() {
    const { open } = this;
    if (!open) return;
    this.dropCards();
    open.pages.dispose();
    open.spot.binder.set(0);
    this.behind.add(open.spot.binder.group);
    this.open = undefined;
  }

  private get isReady() {
    return !this.away && !!this.open && !this.open.isClosing && this.open.t === 1;
  }

  private turn(by: number) {
    const { open } = this;
    if (!open || !this.isReady || this.held) return;
    if (!open.pages.turning.goTo(open.pages.turning.turned + by)) return;
    if (isCalm()) open.pages.turning.settle();
    this.turned(open);
  }

  /** Another page is open now, or will be in a moment. */
  private turned({ pages, spot }: Open) {
    const { showing, binding } = pages, numbers = showing.map((page) => page + 1).join(' and ');
    rememberPage(spot.set.id, showing[0]);
    navigator.vibrate?.(5);
    this.refresh();
    this.ui.announce(`Page ${numbers} of ${binding.pages}`);
  }

  private press(key: string) {
    if (this.away) return;
    if (key === 'Escape') this.held ? this.putBack() : this.close();
    else if (key === 'ArrowRight' || key === 'PageDown') this.turn(1);
    else if (key === 'ArrowLeft' || key === 'PageUp') this.turn(-1);
  }

  // Looking at a card.

  private lying(pocket: number): Lying {
    const { open, binderLayout: { s, x, y, raise } } = this;
    if (!open) return { x, y, s };
    const at = pocketAt(pocket % PER_PAGE, open.pages.binding.placeOf(Math.floor(pocket / PER_PAGE)).isLeft);
    return { x: x + at.x * s, y: y + (raise + at.y) * s, s };
  }

  private async lookAt(pocket: number | undefined) {
    const { open, world, root } = this, info = pocket === undefined ? undefined : open?.info.pockets[pocket];
    if (!open || !this.isReady || this.held || pocket === undefined || !info?.owned || this.returning.some((card) => card.pocket === pocket)) return;
    world.tilt.ask();
    const turn = this.loading = ++this.asked, back = await this.art.cardBack(open.info.cardBack);
    const held = await HeldCard.take(world, root, pocket, { ...info, owned: info.owned }, open.info.foil, back, () => this.lying(pocket));
    if (turn === this.loading) this.loading = undefined;
    if (turn !== this.asked || this.open !== open || !this.isReady || !this.pocketsShown.includes(pocket)) return held.dispose();
    this.held = held;
    open.pages.takeOut(pocket, true);
    world.motion.centre();
    navigator.vibrate?.(8);
    this.ui.title(info.name);
    this.ui.collection.showHeld({ ...info, owned: info.owned }, open.info.pockets.length);
    this.ui.announce(`${info.name}, ${info.rarity}. ${pulls(info.owned)}`);
    this.refresh();
  }

  private putBack() {
    const { held } = this;
    this.asked++;
    if (!held) return;
    this.held = undefined;
    held.putBack();
    this.returning.push(held);
    this.hideWords();
    this.refresh();
    // Otherwise the keyboard is on another tab already.
    if (!this.away) this.ui.collection.focusPocket(this.pocketsShown.indexOf(held.pocket));
  }

  // What a finger or the mouse is on.

  private spotAt(at: THREE.Vector3) {
    const { spines, s } = this.shelfLayout;
    return this.spots.find((_, i) => Math.abs(at.x - spines[i].x) < (SPINE * s) / 2 && Math.abs(at.y - spines[i].y) < (COVER_H * s) / 2);
  }

  private pocketAtPoint(at: THREE.Vector3) {
    const { open, binderLayout: { s, x, y, raise } } = this;
    if (!open) return undefined;
    const { binding, showing } = open.pages, isLeft = binding.isSpread && at.x < x, page = showing.find((page) => binding.placeOf(page).isLeft === isLeft);
    const i = pocketUnder((at.x - x) / s, (at.y - y) / s - raise, isLeft);
    return page === undefined || i === undefined ? undefined : page * PER_PAGE + i;
  }

  tap(x: number, y: number) {
    if (this.held) return this.putBack();
    const at = this.world.at(x, y);
    if (this.open) void this.lookAt(this.pocketAtPoint(at));
    else this.pick(this.spotAt(at));
  }

  hover(at?: THREE.Vector3) {
    if (!at) {
      this.hovered = undefined;
      return undefined;
    }
    if (this.held) return 'grab';
    if (this.open) {
      this.hovered = undefined;
      const pocket = this.isReady ? this.pocketAtPoint(at) : undefined;
      return pocket !== undefined && this.open.info.pockets[pocket]?.owned ? 'pointer' : undefined;
    }
    this.hovered = this.spotAt(at);
    return this.hovered && 'pointer';
  }

  wheel(dx: number) {
    const by = this.wheel_.push(dx);
    if (by) this.turn(by);
  }

  hold(at: THREE.Vector3): Hold | undefined {
    const { open, world, binderLayout: { s, y, raise } } = this;
    if (!open || !this.isReady || this.held) return undefined;
    const grip = open.pages.turning.grab(clamp(((at.y - y) / s - raise) / (PAGE_H / 2), -1, 1)), across = PAGE_W * s;
    return {
      // A finger is never quite still, so a tap would lift the page.
      move: ({ dx }) => { if (Math.abs(dx) > 8) grip.drag((dx - Math.sign(dx) * 8) / world.view.px / across); },
      release: (cancelled) => { if (grip.release(cancelled)) this.turned(open); },
    };
  }

  // Where everything is.

  step(dt: number) {
    const { world, root, behind, shade } = this, { view, lean } = world;
    const to = this.away ? 0 : 1;
    this.shown = isCalm() ? to : this.shown + (to - this.shown) * ease(7.5, dt);
    root.visible = this.shown > HIDDEN;
    this.wheel_.step(dt);
    if (!root.visible) return;

    this.shelfLayout = layOutShelf(view, Math.max(1, this.spots.length), this.ui.tabs.height);
    this.binderLayout = layOutBinder(view, this.ui.tabs.height);
    root.position.x = (this.shown - 1) * view.w * AWAY;
    this.sway += ((this.held ? 0 : 1) - this.sway) * ease(this.held ? 14 : 4, dt);
    this.stepOpen(dt);

    const { open } = this, near = open ? smooth(0.1, 0.6, open.t) : 0, turn = this.held ? 0 : 1;
    root.rotation.y += (lean.y * -0.07 * turn - root.rotation.y) * ease(6, dt);
    root.rotation.x += (lean.x * -0.04 * turn - root.rotation.x) * ease(6, dt);
    behind.position.z = -RECEDE * near;
    this.bookcase.place(view, this.shelfLayout, COVER_H * this.shelfLayout.s, MIDDLE);
    this.spots.forEach((spot, i) => {
      if (spot !== open?.spot) this.stepSpot(spot, i, dt);
      this.stepTick(spot, i, dt);
    });

    // Between the bookcase and the binder.
    shade.position.set(0, MIDDLE, 1.2 - RECEDE * near);
    shade.scale.set(view.w * 1.8, view.h * 1.8, 1);
    shade.material.opacity = 0.6 * near;
    shade.visible = near > 0;
    this.stepVeil(dt);
    this.stepHeld(dt);
    this.arrange();
  }

  private stepVeil(dt: number) {
    const { veil: { position, scale, material }, world: { view }, held } = this;
    position.set(0, MIDDLE, VEIL_Z);
    scale.set(view.w * 1.8, view.h * 1.8, 1);
    material.opacity += ((held ? 0.86 : 0) - material.opacity) * ease(held ? 7 : 6, dt);
    this.veil.visible = material.opacity > 0.004;
  }

  private stepSpot(spot: Spot, i: number, dt: number) {
    const { shelfLayout: { s, spines } } = this, at = spines[i], { binder, rock } = spot;
    spot.lift += ((this.hovered === spot ? 1 : 0) - spot.lift) * ease(12, dt);
    const a = rock.step(dt) * 0.12, tall = (COVER_H * s) / 2, half = (SPINE * s) / 2;
    // It rocks on the corner that stays on the board.
    const pivot = a > 0 ? -half : half;
    this.place(binder.group, s, { x: at.x + pivot - pivot * Math.cos(a) - tall * Math.sin(a), y: at.y - tall + Math.cos(a) * tall - pivot * Math.sin(a), z: spot.lift * LIFT + Math.min(0.8, Math.abs(a) * 26) });
    binder.group.rotation.z = a;
  }

  private stepTick(spot: Spot, i: number, dt: number) {
    const { tick } = spot, { s, spines } = this.shelfLayout, to = isComplete(spot) && spot !== this.open?.spot && spot !== this.pointed ? s : 0;
    tick.position.set(spines[i].x, spines[i].y + ((COVER_H + TICK_SIZE) / 2) * s, 0.1);
    tick.scale.setScalar(isCalm() ? to : tick.scale.x + (to - tick.scale.x) * ease(14, dt));
    tick.visible = tick.scale.x > 0.01 * s;
  }

  /** The binder whose progress shows, because the mouse or the keyboard is on it. */
  private get pointed() {
    return this.open ? undefined : [this.hovered, this.spots[this.ui.collection.focused]].find((spot) => spot && canOpen(spot));
  }

  /** Stands a binder with the middle of its spine at a point. */
  private place(group: THREE.Group, s: number, spine: { x: number; y: number; z: number }) {
    group.scale.setScalar(s);
    group.rotation.set(0, Math.PI / 2, 0);
    group.position.set(spine.x - (SPINE / 2 - BELOW - BOARD / 2) * s, spine.y, spine.z + (SPINE / 2 - BOARD / 2) * s);
  }

  private stepOpen(dt: number) {
    const { open } = this;
    if (!open) return;
    open.t = clamp(open.t + (open.isClosing ? -dt / CLOSING : dt / OPENING), 0, 1);
    if (isCalm()) open.t = open.isClosing ? 0 : 1;
    if (open.isClosing && open.t === 0) return this.shut();
    if (open.pages.binding.isSpread !== this.binderLayout.isSpread) {
      const pocket = this.held?.pocket;
      this.dropCards();
      const [page] = open.pages.showing;
      open.pages.dispose();
      open.pages = this.bind(open.spot, open.info, pocket === undefined ? page : Math.floor(pocket / PER_PAGE));
      this.refresh();
      if (pocket !== undefined) this.ui.collection.focusPocket(this.pocketsShown.indexOf(pocket));
    }
    this.pose(open);
    const { turning } = open.pages;
    open.spot.binder.stepArrows(dt, this.binderLayout.arrows, [turning.hasBack, turning.hasMore]);
    open.pages.step(dt, open.spot.binder.angle, this.sway);
  }

  /** Without putting them back, because their pockets go too. */
  private dropCards() {
    this.asked++;
    for (const card of this.returning) card.dispose();
    this.returning = [];
    if (!this.held) return;
    this.held.dispose();
    this.held = undefined;
    this.hideWords();
  }

  private hideWords() {
    this.ui.title('');
    this.ui.collection.showHeld(undefined);
  }

  /** It is pulled out by its spine, comes closer while it turns to its cover, and opens. */
  private pose({ t, spot }: Open) {
    const { binderLayout: at, shelfLayout, sway } = this, { binder } = spot, { group } = binder;
    const spine = shelfLayout.spines[this.spots.indexOf(spot)];
    const pull = smooth(0, 0.3, t), carry = smooth(0.13, 0.62, t), turn = smooth(0.16, 0.66, t), spread = smooth(0.5, 1, t);
    binder.sheets.position.y = at.raise;
    binder.set(clamp((t - 0.52) / 0.48, 0, 1));
    const s = shelfLayout.s * (at.s / shelfLayout.s) ** carry;

    // The point of the binder that is led along the way: first the middle of the spine, then that of the cover, then the rings.
    const middle = BELOW + BOARD / 2, px = SPINE / 2 - BOARD / 2 + (COVER_W / 2) * turn, pz = SPINE / 2 - middle + (SPINE / 2) * turn;
    const point = new THREE.Vector3(px * (1 - spread), 0, pz * (1 - spread));
    const lean = { x: this.world.lean.x * sway, y: this.world.lean.y * sway }, yaw = (1 - turn) * (Math.PI / 2);
    group.rotation.set(lean.x * 0.12 * carry, yaw + lean.y * 0.16 * carry * (1 - 0.6 * spread), Math.sin(turn * Math.PI) * -0.07);
    group.scale.setScalar(s);
    point.applyEuler(group.rotation).multiplyScalar(s);
    const out = COVER_W * shelfLayout.s * 0.9 * pull * (1 - carry);
    group.position.set(
      spine.x * (1 - carry) + at.x * spread - point.x,
      spine.y + (at.y - spine.y) * carry + Math.sin(carry * Math.PI) * 0.5 - point.y,
      out + Math.sin(carry * Math.PI) * 1.5 - point.z,
    );
  }

  private stepHeld(dt: number) {
    const { near } = this.binderLayout;
    this.held?.step(dt, this.lying(this.held.pocket), near);
    this.returning = this.returning.filter((card) => {
      if (!card.step(dt, this.lying(card.pocket), near)) return true;
      this.open?.pages.takeOut(card.pocket, false);
      card.dispose();
      return false;
    });
  }

  private arrange() {
    const { ui, shelfLayout, binderLayout, world: { view } } = this;
    if (this.away) return;
    if (this.open) {
      ui.collection.arrangePockets(this.pocketsShown.map((pocket) => this.lying(pocket)), binderLayout.s, view);
      const { x, y, s, arrows } = binderLayout;
      ui.collection.arrangeArrows(arrows.map((at) => ({ x: x + at.x * s, y: y + at.y * s })), view);
      if (binderLayout.beside) ui.collection.arrangeFacts(binderLayout.beside, view);
    } else ui.collection.arrangeSpines(shelfLayout.spines, SPINE * shelfLayout.s, COVER_H * shelfLayout.s, view);
    const spot = this.pointed;
    ui.collection.showProgress(spot?.shelved && { ...this.overSpine(spot), ...spot.shelved });
  }

  /** Where its progress goes on the page. The shelf leans along with the mouse. */
  private overSpine(spot: Spot) {
    const { s, spines } = this.shelfLayout, { x, y } = spines[this.spots.indexOf(spot)];
    const at = this.root.localToWorld(new THREE.Vector3(x, y + (COVER_H / 2 + OVER) * s, spot.lift * LIFT)).project(this.world.camera);
    return { left: ((at.x + 1) / 2) * innerWidth, top: ((1 - at.y) / 2) * innerHeight };
  }
}
