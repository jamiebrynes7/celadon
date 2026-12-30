import type { Texture } from 'three';
import { designOf, type HomeInfo, type OpenedPack, type Payment, type WaitingPack } from './api.ts';
import wrinkleUrl from './assets/wrinkle.webp';
import { Art } from './gl/art.ts';
import { Card } from './gl/card.ts';
import { FOIL_NAMES } from './gl/foils.ts';
import { Pack } from './gl/pack.ts';
import { plainBack } from './gl/plain.ts';
import type { Choice } from './home/choice.ts';
import { countdown } from './home/countdown.ts';
import { CollectionPhase } from './collection/collection-phase.ts';
import { HomePhase, type HomeArt } from './home/home-phase.ts';
import { Visits } from './home/visits.ts';
import { Hand } from './opening/hand.ts';
import { listen } from './opening/input.ts';
import { PackPhase } from './opening/pack-phase.ts';
import type { Phase } from './opening/phase.ts';
import { StackPhase } from './opening/stack-phase.ts';
import { SummaryPhase } from './opening/summary-phase.ts';
import { NEUTRAL, World, wrapperLight } from './opening/world.ts';
import { browserNotes } from './notes.ts';
import { Session } from './session.ts';
import { Arrivals } from './store/arrivals.ts';
import { sellPack } from './store/sell.ts';
import { StorePhase } from './store/store-phase.ts';
import { TABS, type Tab, type Ui } from './ui.ts';

const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));

/** The game in 3D: home, the store and the collection, then an opening (pack, stack and summary), and home again. */
export class Game {
  private world: World;
  private ui: Ui;
  private art: Art;
  private home!: HomePhase;
  private store!: StorePhase;
  private collection!: CollectionPhase;
  private pack: PackPhase;
  private phase?: Phase;
  private visits: Visits;
  private session = new Session();
  private arrivals = new Arrivals(browserNotes());
  /** A set is on its way to its peg. */
  private isReceiving = false;
  private isPressed!: () => boolean;

  private hand?: Hand;
  /** Cards on their way off the screen. */
  private leaving?: Hand;
  /** One of everything, never shown: Three.js drops a shader along with its last user. */
  private warm: (Card | Pack)[] = [];

  /** Throws if the browser has no WebGL. */
  constructor(ui: Ui) {
    this.ui = ui;
    this.world = new World(ui.canvas);
    this.art = new Art(this.world.textures);
    this.pack = new PackPhase(this.world, ui, () => this.takeOutCards());
    this.visits = new Visits({
      isOpen: () => !!this.tab && !this.home.isBusy,
      fetch: () => this.session.refresh(),
      show: (info) => {
        ui.settings.show(info);
        return ui.settings.isOpen ? undefined : this.showHome();
      },
      fail: () => this.sayWhatIsMissing(),
      tick: (ms) => { ui.store.next.textContent = countdown(ms); },
    });
  }

  /** Starts on Packs, or on the store. */
  async start(tab: Tab) {
    const { world, ui } = this;
    const wrinkle = await world.textures.load(wrinkleUrl, 'data');
    if (!wrinkle) throw new Error('the foil texture did not load');
    this.home = new HomePhase(world, ui, wrinkle, this.session, (choice) => {
      // Before anything else, while iOS still takes it for a part of the gesture.
      world.tilt.ask();
      void this.open(choice);
    });
    await this.compileShaders(wrinkle);

    this.store = new StorePhase(world, ui, wrinkle, this.session);
    this.collection = new CollectionPhase(world, ui, this.art);

    this.isPressed = listen(ui.canvas, world, () => this.phase);
    ui.tabs.onPick = (tab) => void this.turnTo(tab);
    ui.home.empty.onclick = () => void this.turnTo('store');
    ui.store.onPay = (payment) => void this.pay(payment);
    ui.skip.onclick = () => void this.summarise();
    ui.leave.onclick = ui.done.onclick = () => void this.goHome();
    // iOS may take the click that ends a tap for a gesture, where it refused the lifted finger just before.
    ui.canvas.addEventListener('click', () => { if (this.hand || this.home.isBusy || this.collection.isLooking) world.tilt.ask(); });
    ui.settings.onGear = () => this.openSettings();
    ui.settings.onClose = () => void this.visits.refresh();
    this.addTiltSwitch();
    this.run();
    await this.goHome(tab);
    // Ahead of the first look at it.
    try {
      if (!this.session.shelf) await this.showCollection();
      await this.collection.warm();
    } catch (error) {
      console.warn('loading the collection failed', error);
    }
  }

  /** The first use of each shader otherwise stalls a frame for up to 300 ms. */
  private async compileShaders(wrinkle: Texture) {
    const { gl, scene, camera, burst } = this.world, back = plainBack();
    this.warm = [new Pack(wrinkle), ...FOIL_NAMES.map((foil) => new Card(back, foil))];
    for (const w of this.warm) scene.add(w.group);
    burst.mesh.visible = true;
    await gl.compileAsync(scene, camera);
    gl.render(scene, camera);
    gl.clear();
    burst.mesh.visible = false;
    for (const w of this.warm) scene.remove(w.group);
    back.dispose();
  }

  private addTiltSwitch() {
    const { world: { tilt }, ui } = this;
    if (!tilt.hasSwitch) return;
    const showSwitch = ui.settings.addSwitch('Tilt', (isOn) => {
      tilt.turn(isOn);
      show();
    });
    const show = () => showSwitch(tilt.isOn, tilt.isDeclined
      ? 'Your phone said no. It asks again next time'
      : 'Cards move with your phone');
    tilt.onAnswer = show;
    show();
  }

  private openSettings() {
    const { home, ui } = this;
    // As with the tabs, the ball keeps its pack until the opening.
    if (home.isBusy) return home.skip();
    // Another finger may hold a pack.
    if (!this.isPressed()) ui.settings.open();
  }

  private run() {
    let last = performance.now();
    const frame = (now: number) => {
      requestAnimationFrame(frame);
      const dt = Math.min(Math.max(now - last, 0) / 1000, 0.05);
      last = now;
      // The tab waits behind the settings, as it was. Only the tilt goes on, so that it is straight again by then if it was switched off.
      if (this.ui.settings.isOpen) return this.world.motion.step(dt);
      this.world.begin(dt, this.phase === this.pack ? 0.5 : this.tab ? 0.3 : 0);
      this.home.step(dt);
      this.store.step(dt);
      this.collection.step(dt);
      this.pack.step(dt);
      if (this.phase !== this.pack && !this.tab) this.phase?.step(dt);
      this.leaving?.step(dt);
      this.world.finish(dt);
    };
    requestAnimationFrame(frame);
  }

  /** The tab that is on screen. None is during an opening. */
  private get tab(): Tab | undefined {
    if (!this.phase) return undefined;
    return TABS.find((tab) => this.phaseOf(tab) === this.phase);
  }

  /** Whether a tab is on screen with nothing going on, so that the page could be loaded anew. */
  get isQuiet() {
    const { tab, session, arrivals } = this;
    if (!tab || this.isPressed() || session.isSaving || this.isReceiving || this.ui.settings.isOpen) return false;
    const { home } = session;
    // A set is about to arrive.
    if (home && (arrivals.isCalling(home) || tab === 'store' && arrivals.of(home).length > 0)) return false;
    return this.phaseOf(tab).isQuiet;
  }

  private phaseOf(tab: Tab) {
    return { collection: this.collection, packs: this.home, store: this.store }[tab];
  }

  private async turnTo(tab: Tab) {
    const { home, store, collection, ui, tab: before } = this;
    // The ball keeps its pack until the opening.
    if (home.isBusy) return home.skip();
    if (!before || before === tab) return;
    this.session.clearTrouble();
    // The tabs are side by side, so home goes to the side that is away from the one that comes.
    if (tab !== 'packs') home.makeWay(tab);
    if (before === 'store') store.leave();
    else if (before === 'collection') collection.leave();
    this.phase = this.phaseOf(tab);
    this.phaseOf(tab).enter();
    ui.tabs.show(tab);
    await this.redraw();
    await this.visits.refresh();
  }

  private async pay(payment: Payment) {
    const { store, session } = this, { frontPack: pack } = store;
    if (!pack) return;
    await sellPack(session, this.visits, this.ui, pack, payment, () => store.tell(), async () => {
      store.sold(pack);
      await this.redraw();
    });
  }

  /** To the packs, or to the store if a set arrives there or it is asked for. */
  private async goHome(asked: Tab = 'packs') {
    const { world, ui, hand } = this;
    if (this.tab) return;
    const wasClosed = this.pack.isClosed, [gift] = this.arrivals.of(this.session.home);
    const tab = gift ? 'store' : asked, phase = this.phaseOf(tab);
    this.phase = phase;
    this.hand = undefined;
    ui.corner.coins.countNext();
    ui.tabs.show(tab);
    ui.skip.hidden = ui.leave.hidden = ui.done.hidden = true;
    ui.hideEarnings();
    this.pack.drop();
    world.calm();
    phase.enter();
    if (hand) void this.clear(hand, wasClosed);
    await this.showHome();
    await this.visits.refresh();
  }

  private async clear(hand: Hand, wasClosed: boolean) {
    this.leaving?.dispose();
    this.leaving = wasClosed ? undefined : hand;
    if (wasClosed) return hand.dispose();
    hand.clear();
    await pause(900);
    if (this.leaving !== hand) return;
    this.leaving = undefined;
    hand.dispose();
  }

  /** Shows on the open tab what this page knows by now. Only the news asks the server for the collection. */
  private async redraw() {
    const { session: { home }, tab } = this;
    if (tab !== 'collection') return this.showHome();
    if (home) this.ui.corner.show(this.arrivals.before(home));
    this.showShelf();
  }

  private sayWhatIsMissing() {
    const { session, ui, tab } = this;
    if (!session.home || tab === 'collection' && !session.shelf) ui.say(`Can’t reach your ${tab === 'collection' ? 'collection' : 'packs'}. Trying again`);
  }

  private async showCollection() {
    if (!(await this.session.refreshShelf())) return;
    this.showShelf();
    if (this.tab === 'collection') this.ui.say('');
  }

  private showShelf() {
    const { home, shelf } = this.session;
    if (home && shelf) this.collection.show(this.arrivals.shelfBefore(shelf, home));
  }

  /** Shows what there is on whichever tab is open. A set that was unlocked is shown once it arrives in the store. */
  private async showHome() {
    const { ui, home, store, arrivals, session: { home: info } } = this;
    if (!info) return;
    if (this.tab) ui.corner.show(arrivals.before(info));
    if (this.tab === 'collection') return this.showCollection();
    // Before the pictures load, as the player may leave meanwhile.
    if (this.tab === 'store') arrivals.answer(info);
    const art = await this.loadArt(info);
    // The ball may have taken a pack while the pictures loaded, and newer news may be there.
    if (home.isBusy || this.session.home !== info) return;
    const [gift] = arrivals.of(info);
    // The settings may have been opened while the pictures loaded.
    if (this.tab === 'packs' && arrivals.isCalling(info) && !home.isHeld && !ui.settings.isOpen) return this.turnTo('store');
    if (this.tab === 'store') store.show(arrivals.before(info), art.packs);
    else if (this.tab === 'packs') home.show(arrivals.before(info), art);
    if (this.tab === 'store' && gift) void this.receive(gift, art.packs);
  }

  /** If the player left before there was anything to see, the set arrives when they are back in the store. */
  private async receive(gift: WaitingPack, art: HomeArt['packs']) {
    if (this.isReceiving) return;
    this.isReceiving = true;
    if (await this.store.receive(gift, art.get(designOf(gift))!)) this.arrivals.saw(gift.set.id);
    this.isReceiving = false;
    await this.redraw();
  }

  private async loadArt({ waiting, halfOpen, store }: HomeInfo): Promise<HomeArt> {
    const { art } = this, designs = new Map([...waiting, ...halfOpen, ...store.lanes.flatMap(({ set, wrapper }) => (wrapper ? [{ set, wrapper }] : []))].map((p) => [designOf(p), p]));
    const [packs, cardBacks] = await Promise.all([
      Promise.all([...designs].map(async ([design, p]) => [design, await art.pack(p)] as const)),
      Promise.all(halfOpen.map(async ({ set, cardBack }) => [set.id, await art.cardBack(cardBack)] as const)),
    ]);
    return { packs: new Map(packs), cardBacks: new Map(cardBacks) };
  }

  private async open(choice: Choice) {
    const { art, home, ui } = this;
    let opened: OpenedPack;
    try {
      opened = await this.session.open(choice);
    } catch (error) {
      console.error(error);
      await home.refuse();
      return this.visits.refresh();
    }
    const [{ front, back }, cardBack] = await Promise.all([art.pack(opened), art.cardBack(opened.cardBack)]);
    await home.caught();
    ui.tabs.show(undefined);
    this.present(opened, front, back, cardBack);
  }

  private present(opened: OpenedPack, front: Texture, back: Texture, cardBack: Texture) {
    const { world, ui, pack } = this, { wrapper } = opened, shelf = this.home.handOver();
    const hand = new Hand(world, opened, cardBack);
    this.hand = hand;
    shelf.setArt(front, back);
    // Another device may have turned more cards since home was drawn.
    shelf.showProgress(opened.cards.length, opened.seen, cardBack);
    pack.present(shelf, hand);
    this.phase = pack;
    world.backdrop.tint.copy(wrapperLight(wrapper.tint)).lerp(NEUTRAL, 0.25);
    world.motion.centre();
    ui.tint(wrapper.tint);
    ui.leave.hidden = false;
    if (hand.gone === hand.cards.length) return void this.summarise();
    ui.skip.hidden = false;
    ui.say('');
  }

  private takeOutCards() {
    const { hand, session } = this;
    if (hand) this.phase = new StackPhase(this.world, this.ui, hand, (count) => session.see(hand.opened, count), () => void this.summarise());
  }

  /** Asks what the finished pack changed while the player still looks at its cards. If that fails, the next tab asks again. */
  private async lookAhead() {
    try {
      const info = await this.session.refresh();
      if (info) await this.loadArt(info);
    } catch (error) {
      console.warn('looking ahead failed', error);
    }
  }

  private async summarise() {
    const { hand, ui } = this;
    if (!hand) return;
    ui.skip.hidden = ui.leave.hidden = true;
    this.session.finish(hand.opened);
    void this.lookAhead();
    if (!hand.isLoaded) ui.say('Loading cards');
    await hand.loaded;
    if (this.hand !== hand) return;
    this.pack.drop();
    this.phase = new SummaryPhase(this.world, ui, hand);
    ui.done.hidden = false;
  }
}
