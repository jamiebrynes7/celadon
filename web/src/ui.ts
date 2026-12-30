import { coinsFrom, type CardInfo, type OwnedCard, type Pocket, type HalfOpen, type HomeInfo, type Payment } from './api.ts';
import { isCalm } from './calm.ts';
import { element } from './element.ts';
import { Balance } from './home/balance.ts';
import { MIDDLE, type HomeLayout, type Place } from './home/layout.ts';
import type { SetPile } from './home/piles.ts';
import { COIN, TICKET, svg } from './store/icons.ts';
import { CARD_H, CARD_W, PACK_H, PACK_W } from './gl/size.ts';
import { pulls } from './collection/pulls.ts';
import { rarityPath } from './collection/rarity.ts';
import { TICK } from './collection/tick.ts';
import { settings } from './settings.ts';
import { offer } from './store/payment.ts';

const plural = (n: number, one: string) => `${n} ${one}${n === 1 ? '' : 's'}`;

/** A coin with an amount that was earned. */
function earned(coins: number) {
  const coin = svg(COIN), amount = document.createElement('b'), unit = document.createElement('span');
  amount.textContent = `+${coins}`;
  unit.className = 'unseen';
  unit.textContent = coins === 1 ? ' coin' : ' coins';
  return [coin, amount, unit];
}

export const TABS = ['collection', 'packs', 'store'] as const;
export type Tab = (typeof TABS)[number];

/** What the player has, in the corner of every tab. */
const corner = {
  tickets: new Balance(element('tickets-amount'), element('tickets-gain')),
  coins: new Balance(element('coins-amount'), element('coins-gain')),

  show({ tickets, coins, waiting }: HomeInfo) {
    corner.tickets.show(tickets);
    corner.coins.show(coins);
    tabs.count(waiting.length);
  },
};
element('tickets').prepend(svg(TICKET));
element('coins').prepend(svg(COIN));

/** How many pixels the phone itself covers: the home bar at the bottom, and the notch at the sides. */
const edges = {
  bottom: 0,
  side: 0,

  measure() {
    const { left, right, bottom } = element('safe').getBoundingClientRect();
    edges.bottom = innerHeight - bottom;
    edges.side = Math.max(left, innerWidth - right);
  },
};

const tabs = {
  root: element('tabs'),
  collection: element<HTMLButtonElement>('tab-collection'),
  packs: element<HTMLButtonElement>('tab-packs'),
  store: element<HTMLButtonElement>('tab-store'),
  waiting: element('tab-waiting'),
  onPick: (_: Tab) => {},
  /** How many pixels are taken at the bottom of the screen: by them, or only by the home bar if they are at the top. */
  height: 0,

  /** Without a tab they are gone. */
  show(tab: Tab | undefined) {
    if (tab) document.body.dataset.tab = tab;
    else delete document.body.dataset.tab;
    for (const t of TABS) tabs[t].ariaCurrent = t === tab ? 'page' : null;
    if (tab) tabs.measure();
  },
  /** Shows on Packs how many wait there. */
  count(waiting: number) {
    const { waiting: badge } = tabs, before = Number(badge.textContent);
    badge.hidden = waiting === 0;
    badge.textContent = String(waiting);
    tabs.packs.ariaLabel = waiting ? `Packs, ${waiting} waiting` : 'Packs';
    if (waiting > before && !isCalm()) badge.animate([{ transform: 'scale(1.7)' }, { transform: 'none' }], { duration: 500, easing: 'cubic-bezier(.3,1.6,.5,1)' });
  },
  measure() {
    const { top, height } = tabs.root.getBoundingClientRect();
    if (height) tabs.height = top > innerHeight / 2 ? innerHeight - top : edges.bottom;
  },
};
for (const t of TABS) tabs[t].onclick = () => tabs.onPick(t);
edges.measure();
const measure = () => {
  edges.measure();
  tabs.measure();
};
addEventListener('resize', measure);
// A phone may say what it covers only after it has said how large the page is.
new ResizeObserver(measure).observe(element('safe'));

/** The point of the page that is at a point in world units. */
const onPage = (x: number, y: number, { px }: { px: number }) => [innerWidth / 2 + x * px, innerHeight / 2 - (y - MIDDLE) * px];

/** Moves an element's middle to a point in world units. view is in world units too, and px is pixels per unit. */
function put(e: HTMLElement, x: number, y: number, view: { px: number }) {
  const [left, top] = onPage(x, y, view);
  const to = `translate(${left.toFixed(1)}px, ${top.toFixed(1)}px) translate(-50%, -50%)`;
  if (e.style.transform !== to) e.style.transform = to;
}

/** Lays an element over a pack. */
function cover(e: HTMLElement, { x, y, s }: Place, view: { px: number }) {
  put(e, x, y, view);
  e.style.width = `${PACK_W * s * view.px}px`;
  e.style.height = `${PACK_H * s * view.px}px`;
}

/** Makes as many buttons in a place as are needed, and keeps those that are there, along with the keyboard's place. */
function buttonsIn(place: HTMLElement, count: number, onPick: (i: number) => void) {
  while (place.children.length > count) place.lastElementChild!.remove();
  while (place.children.length < count) {
    const button = document.createElement('button'), i = place.children.length;
    button.type = 'button';
    button.onclick = () => onPick(i);
    place.append(button);
  }
  return [...place.children] as HTMLButtonElement[];
}

/** The words around the packs on home. The buttons are for keyboards and screen readers: fingers take the packs themselves. */
const home = {
  root: element('home'),
  piles: element('piles'),
  halfOpen: element<HTMLButtonElement>('half-open'),
  empty: element<HTMLButtonElement>('empty'),
  onPile: (_: number) => {},
  /** A key asks to go on. The button that was used last may be gone by then, so it counts anywhere on the page. */
  onSkip: () => {},
  /** The keyboard came to a pile, or to the half-open packs after the last one. */
  onFocus: (_: number) => {},

  count(piles: SetPile[], halfOpen: HalfOpen[]) {
    home.empty.hidden = piles.length > 0;
    buttonsIn(home.piles, piles.length, (i) => home.onPile(i)).forEach((button, i) => {
      const { set, packs } = piles[i], number = document.createElement('b'), name = document.createElement('span');
      button.hidden = packs.length === 0;
      number.textContent = String(packs.length);
      name.textContent = set.name;
      button.replaceChildren(number, name);
      button.ariaLabel = `Open a ${set.name} pack. ${packs.length} waiting`;
    });

    const [first] = halfOpen;
    home.halfOpen.hidden = !first;
    if (!first) return;
    const left = first.seen === 0 ? 'Not opened yet' : first.seen === first.cards ? 'All cards seen' : `${plural(first.cards - first.seen, 'card')} left`;
    home.halfOpen.textContent = halfOpen.length > 1 ? `${halfOpen.length} to finish` : left;
    home.halfOpen.ariaLabel = `Carry on with the ${first.wrapper.name} pack. ${left}`;
  },

  /** Goes dark with the table. */
  dim(dark: number) {
    home.root.style.opacity = dark > 0.004 ? (1 - dark).toFixed(2) : '';
  },

  /** The words slide with the table. x and y are how far it is from its place, in world units. */
  slide(x: number, y: number, { px }: { px: number }) {
    home.root.style.translate = Math.hypot(x, y) * px > 0.5 ? `${(x * px).toFixed(1)}px ${(-y * px).toFixed(1)}px` : '';
  },

  /** Puts the words where the packs are. */
  arrange({ piles, halfOpen }: HomeLayout, view: { px: number }) {
    const under = ({ x, y, s }: Place) => [x, y - (PACK_H * s * 1.08) / 2 - 14 / view.px] as const;
    [...home.piles.children].forEach((button, i) => { if (piles[i]) cover(button as HTMLElement, piles[i], view); });
    put(home.halfOpen, ...under(halfOpen), view);
    cover(home.empty, piles[0], view);
  },
};

home.piles.addEventListener('focusin', (e) => home.onFocus([...home.piles.children].indexOf(e.target as Element)));
home.halfOpen.addEventListener('focus', () => home.onFocus(home.piles.children.length));
addEventListener('keydown', ({ key, repeat }) => { if (!repeat && ['Enter', ' ', 'Escape'].includes(key)) home.onSkip(); });

/** The words in the store, and the buttons that keyboards and screen readers use for its packs. */
const store = {
  root: element('store'),
  next: element('next'),
  pegs: element('pegs'),
  offers: element('offer'),
  pay: { ticket: element<HTMLButtonElement>('pay-ticket'), coins: element<HTMLButtonElement>('pay-coins') },
  onPick: (_: number) => {},
  onFocus: (_: number) => {},
  onPay: (_: Payment) => {},
  onEscape: () => {},

  /** What to say of the pack on each peg. An empty peg has nothing to pick. */
  list(pegs: (string | undefined)[]) {
    buttonsIn(store.pegs, pegs.length, (i) => store.onPick(i)).forEach((button, i) => {
      button.hidden = !pegs[i];
      button.ariaLabel = pegs[i] ?? '';
    });
  },
  /** Hangs out a banner, or takes it down if there is nothing to say. */
  banner(lines: readonly string[] = []) {
    const banner = element('banner');
    // As with say, the same text again would be read out again.
    if ([...banner.children].map((part) => part.textContent).join() === lines.join()) return;
    banner.replaceChildren(...lines.flatMap((line) => {
      const part = document.createElement('span');
      part.textContent = line;
      return [part, ' '];
    }));
  },
  /** Offers the pack that is near, or nothing. */
  offer(info?: HomeInfo) {
    store.offers.hidden = !info;
    store.pegs.inert = !!info;
    if (!info) return;
    offer(store.pay, info);
    element('coin-price').textContent = String(info.store.coinPrice);
  },
  focusOffer() {
    store.pay.ticket.focus();
  },
  /** Only if the keyboard was used, because the buttons that had its place are gone. */
  focusPeg(i: number) {
    if (document.activeElement === document.body && keyboard) (store.pegs.children[i] as HTMLElement | undefined)?.focus();
  },
  /** Puts the buttons of the pegs over their packs. */
  arrange(pegs: { x: number; y: number }[], s: number, view: { px: number }) {
    [...store.pegs.children].forEach((child, i) => {
      const button = child as HTMLElement;
      if (!pegs[i] || button.hidden) return;
      cover(button, { x: pegs[i].x, y: pegs[i].y - (PACK_H * s) / 2, s }, view);
    });
  },
};
store.pegs.addEventListener('focusin', (e) => store.onFocus([...store.pegs.children].indexOf(e.target as Element)));
store.pay.ticket.onclick = () => store.onPay('ticket');
store.pay.coins.onclick = () => store.onPay('coins');
addEventListener('keydown', (e) => { if (e.key === 'Escape') store.onEscape(); });

/** The words of the shelf and the binder, and the buttons that keyboards and screen readers use for what is drawn. */
const collection = {
  root: element('collection'),
  spines: element('spines'),
  progress: element('progress'),
  binder: element('open-binder'),
  pockets: element('pockets'),
  held: element('held'),
  toShelf: element<HTMLButtonElement>('to-shelf'),
  back: element<HTMLButtonElement>('page-back'),
  on: element<HTMLButtonElement>('page-on'),
  onSpine: (_: number) => {},
  /** Picks one of the pockets that show, by its place among them. */
  onPocket: (_: number) => {},
  onTurn: (_: 1 | -1) => {},
  onPutBack: () => {},
  onClose: () => {},
  onKey: (_: string) => {},

  showClose(isOpen: boolean) {
    collection.toShelf.hidden = !isOpen;
  },
  list(spines: { label: string; isOn: boolean }[], isOpen: boolean) {
    collection.spines.inert = isOpen;
    buttonsIn(collection.spines, spines.length, (i) => collection.onSpine(i)).forEach((button, i) => {
      button.ariaLabel = spines[i].label;
      button.ariaDisabled = String(!spines[i].isOn);
    });
  },
  /** Without a binder none is open. */
  showBinder(binder: { owned: number; pockets: Pocket[]; showing: number[]; hasBack: boolean; hasMore: boolean } | undefined, isHeld: boolean) {
    collection.binder.hidden = !binder;
    collection.binder.inert = isHeld;
    collection.binder.classList.toggle('is-covered', isHeld);
    if (!binder) return;
    const { owned, pockets, showing, hasBack, hasMore } = binder;
    fill(element('owned'), owned, pockets.length);
    collection.back.ariaDisabled = String(!hasBack);
    collection.on.ariaDisabled = String(!hasMore);
    buttonsIn(collection.pockets, showing.length, (i) => collection.onPocket(i)).forEach((button, i) => {
      const { number, name, rarity, owned } = pockets[showing[i]];
      button.ariaLabel = `${number}, ${name}, ${rarity}${owned ? '' : '. Missing'}`;
      button.ariaDisabled = String(!owned);
    });
  },
  /** Shows what there is to say about the card held up. */
  showHeld(card?: Pocket & { owned: OwnedCard }, cards = 0) {
    collection.held.hidden = !card;
    if (!card) return;
    const symbol = svg([{ path: rarityPath(card.rarity), fill: 'currentColor' }]);
    element('held-kind').replaceChildren(symbol, `${card.rarity} · ${card.number}/${cards}`);
    element('held-pulls').textContent = pulls(card.owned);
    if (keyboard) element('put-back').focus();
  },
  /** Only if the keyboard was used, because the button that had its place is gone. */
  focusPocket(i: number) {
    if (keyboard) (collection.pockets.children[i] as HTMLElement | undefined)?.focus();
  },
  focusSpine(i: number) {
    if (keyboard) (collection.spines.children[i] as HTMLElement | undefined)?.focus();
  },
  arrangeSpines(spines: { x: number; y: number }[], w: number, h: number, view: { px: number }) {
    lay(collection.spines, spines, w, h, view);
  },
  /** The spine that the keyboard is on. */
  get focused() {
    return [...collection.spines.children].findIndex((button) => button.matches(':focus-visible'));
  },
  /** Says over a binder how full it is, or nothing. */
  showProgress(binder: { left: number; top: number; owned: number; cards: number } | undefined) {
    const { progress } = collection;
    progress.classList.toggle('is-on', !!binder);
    if (!binder) return;
    fill(progress, binder.owned, binder.cards);
    const room = 72, left = Math.min(Math.max(binder.left, room), innerWidth - room);
    progress.style.transform = `translate(${left.toFixed(1)}px, ${binder.top.toFixed(1)}px) translate(-50%, -100%)`;
  },
  /** Puts the words about the card held up beside it. */
  arrangeFacts(beside: { x: number; y: number }, view: { px: number }) {
    const [left, top] = onPage(beside.x, beside.y, view), { style } = document.body;
    style.setProperty('--beside-x', `${left.toFixed(0)}px`);
    style.setProperty('--beside-y', `${top.toFixed(0)}px`);
  },
  arrangeArrows([back, on]: { x: number; y: number }[], view: { px: number }) {
    put(collection.back, back.x, back.y, view);
    put(collection.on, on.x, on.y, view);
  },
  /** Puts the buttons of the pockets over their cards, which are s times as large as one held close. */
  arrangePockets(pockets: { x: number; y: number }[], s: number, view: { px: number }) {
    lay(collection.pockets, pockets, CARD_W * s, CARD_H * s, view);
  },
};
for (const back of document.querySelectorAll('.back')) back.prepend(svg([{ path: 'M15.5 3.5L7 12l8.5 8.5-2 2L3 12 13.5 1.5z', fill: 'currentColor' }]));
for (const progress of document.querySelectorAll('.progress')) progress.prepend(svg([{ path: TICK, fill: 'none' }]));
collection.toShelf.onclick = () => collection.onClose();
collection.back.onclick = () => collection.onTurn(-1);
collection.on.onclick = () => collection.onTurn(1);
element('put-back').onclick = () => collection.onPutBack();
addEventListener('keydown', (e) => {
  if (!e.metaKey && !e.ctrlKey && !e.altKey) collection.onKey(e.key);
});

/** How many of a set's cards there are, with a bar. */
function fill(progress: HTMLElement, owned: number, cards: number) {
  const words = progress.querySelector('span')!, text = `${owned} of ${cards}`;
  if (words.textContent !== text) words.textContent = text;
  progress.style.setProperty('--part', String(owned / cards));
  progress.classList.toggle('is-complete', owned === cards);
}

/** Lays the buttons in a place over things of one size. */
function lay(place: HTMLElement, at: { x: number; y: number }[], w: number, h: number, view: { px: number }) {
  [...place.children].forEach((child, i) => {
    if (!at[i]) return;
    const button = child as HTMLElement;
    put(button, at[i].x, at[i].y, view);
    button.style.width = `${w * view.px}px`;
    button.style.height = `${h * view.px}px`;
  });
}

/** Whether the last thing that the player did was with the keyboard. */
let keyboard = false;
addEventListener('keydown', () => { keyboard = true; }, true);
addEventListener('pointerdown', () => { keyboard = false; }, true);

/** The few words and buttons around the pack. */
export const ui = {
  canvas: element<HTMLCanvasElement>('gl'),
  flat: element('flat'),
  leave: element<HTMLButtonElement>('leave'),
  skip: element<HTMLButtonElement>('skip'),
  done: element<HTMLButtonElement>('done'),
  again: element<HTMLButtonElement>('again'),
  corner,
  edges,
  settings,
  tabs,
  home,
  store,
  collection,

  say(text: string) {
    const hint = element('hint');
    // Setting the same text again would make screen readers repeat it.
    if (hint.textContent !== text) hint.textContent = text;
  },
  /** Only for screen readers. Everyone else sees the pack arrive. */
  announce(news: string) {
    const place = element('news');
    // Otherwise the same words again would stay silent.
    place.textContent = '';
    setTimeout(() => { place.textContent = news; }, 100);
  },
  /** Takes the last card's mark away too. */
  title(text: string) {
    element('name').textContent = text;
    element('mark').replaceChildren();
  },
  /** Shows under the title that a card is new, or what it gave. */
  mark({ isNew, coins }: CardInfo) {
    const mark = element('mark');
    mark.classList.toggle('is-new', isNew);
    mark.replaceChildren(...(isNew ? ['New'] : earned(coins)));
    if (!isCalm()) mark.animate([{ opacity: 0, transform: 'translateY(-4px)' }, { opacity: 1, transform: 'none' }], { duration: 350, easing: 'ease-out' });
  },
  /** Shows what a pack gave: the total in the corner where the tabs have the balance, and what each duplicate gave, for placeValue to put on its card. */
  showEarnings(cards: CardInfo[]) {
    const total = element('earned'), coins = coinsFrom(cards);
    total.hidden = coins === 0;
    total.replaceChildren(...earned(coins));
    element('values').replaceChildren(...cards.map((card) => {
      const value = document.createElement('p');
      if (!card.isNew) value.append(...earned(card.coins));
      return value;
    }));
  },
  hideEarnings() {
    ui.showEarnings([]);
  },
  /** Centres the value of the card at index i on a point of the page. */
  placeValue(i: number, x: number, y: number, size: number) {
    const { style } = element('values').children[i] as HTMLElement;
    style.fontSize = `${size.toFixed(1)}px`;
    style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px) translate(-50%, -50%)`;
  },
  /** Takes the values off the cards for as long as one is held up. */
  coverValues(covered: boolean) {
    element('values').classList.toggle('is-covered', covered);
  },
  /** Colours the page to match the pack. */
  tint(colour: string) {
    document.documentElement.style.setProperty('--tint', colour);
  },
};

export type Ui = typeof ui;
