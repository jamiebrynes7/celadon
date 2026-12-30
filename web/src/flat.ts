import { coinsFrom, type BinderInfo, type CardInfo, type HomeInfo, type Lane, type OpenedPack, type OwnedCard, type Payment, type Pocket } from './api.ts';
import { pulls } from './collection/pulls.ts';
import { CELADON, typeColour } from './colours.ts';
import type { Choice } from './home/choice.ts';
import { countdown } from './home/countdown.ts';
import { pilesOf } from './home/piles.ts';
import { Visits } from './home/visits.ts';
import { browserNotes } from './notes.ts';
import { Session } from './session.ts';
import { Arrivals, welcome } from './store/arrivals.ts';
import { comingAfter, inWords, setsAfter } from './store/coming.ts';
import { offer } from './store/payment.ts';
import { sellPack } from './store/sell.ts';
import type { Tab, Ui } from './ui.ts';

/** The game as an ordinary page of buttons and pictures, for browsers without WebGL. */
export class FlatGame {
  private ui: Ui;
  private visits: Visits;
  private session = new Session();
  private arrivals = new Arrivals(browserNotes());
  /** Says which set came, for as long as the store is open. */
  private news = '';
  /** The player asked what opens the next set. */
  private showsCondition = false;
  private screen: Tab | 'opening' | 'pack' = 'packs';
  private list = document.createElement('ul');
  private binders = document.createElement('div');
  private next = document.createElement('p');
  /** What the list was made from. */
  private listed = '';

  constructor(ui: Ui) {
    this.ui = ui;
    document.body.classList.add('is-flat');
    ui.canvas.hidden = true;
    ui.flat.hidden = false;
    ui.done.onclick = () => void this.turnTo('packs');
    ui.tabs.onPick = (tab) => void this.turnTo(tab);
    ui.settings.onClose = () => void this.visits.refresh();
    this.visits = new Visits({
      isOpen: () => this.isOnTab,
      fetch: () => this.session.refresh(),
      show: (info) => {
        ui.settings.show(info);
        return ui.settings.isOpen ? undefined : this.showNews(info);
      },
      fail: () => {
        const { home, shelf } = this.session, isCollection = this.screen === 'collection';
        if (!home || isCollection && !shelf) ui.say(`Can’t reach your ${isCollection ? 'collection' : 'packs'}. Trying again`);
      },
      tick: (ms) => { this.next.textContent = countdown(ms); },
    });
  }

  start(tab: Tab) {
    return this.turnTo(tab);
  }

  /** Whether a tab is on screen with nothing going on, so that the page could be loaded anew. */
  get isQuiet() {
    return this.isOnTab && !this.ui.settings.isOpen && !this.session.isSaving && !this.news && !this.showsCondition;
  }

  private get isOnTab() {
    return this.screen === 'packs' || this.screen === 'store' || this.screen === 'collection';
  }

  private async turnTo(tab: Tab) {
    if (this.screen === 'opening') return;
    if (this.screen !== tab) this.session.clearTrouble();
    this.screen = tab;
    this.news = '';
    this.showsCondition = false;
    this.listed = '';
    this.ui.done.hidden = true;
    this.ui.tabs.show(tab);
    this.ui.title({ packs: 'Your packs', store: 'Store', collection: 'Collection' }[tab]);
    this.ui.tint(CELADON);
    this.list.replaceChildren();
    this.ui.flat.replaceChildren(...(tab === 'store' ? [this.list, this.next] : tab === 'packs' ? [this.list] : [this.binders]));
    if (tab === 'collection') {
      this.ui.say('');
      this.showShelf();
    } else if (this.session.home) this.showHome(this.session.home);
    await this.visits.refresh();
  }

  private async showNews(info: HomeInfo) {
    if (this.screen !== 'collection') return this.showHome(info);
    this.ui.corner.show(info);
    const shelf = await this.session.refreshShelf();
    if (!shelf || this.screen !== 'collection') return;
    this.ui.say('');
    this.showShelf();
  }

  private showShelf() {
    const { home, shelf: known } = this.session;
    if (!home || !known) return;
    const shelf = this.arrivals.shelfBefore(known, home), binders = [...shelf.binders.values()];
    // The same pictures again would flicker.
    const listed = JSON.stringify([shelf.sets, binders]);
    if (listed === this.listed) return;
    this.listed = listed;
    const coming = [...shelf.sets.filter(({ canOpen }) => !canOpen), ...setsAfter(shelf.sets)].map(({ name }) => name), last = document.createElement('p');
    last.textContent = coming.length ? `Coming soon: ${coming.join(', ')}` : '';
    this.binders.replaceChildren(...binders.flatMap(binder), last);
  }

  private showHome(info: HomeInfo) {
    const { ui, screen } = this, { waiting, halfOpen, store, sets, tickets, coins } = info, gifts = this.arrivals.of(info);
    if (gifts.length && screen === 'packs') return void this.turnTo('store');
    for (const { set } of gifts) {
      this.news = `${welcome(set.name).join(' ')} It’s under Packs`;
      this.arrivals.saw(set.id);
    }
    ui.say(this.session.trouble || this.news || (screen === 'packs' ? 'This browser can’t show packs in 3D, so here they are as a list' : `A pack costs 1 ticket or ${inCoins(store.coinPrice)}`));
    ui.corner.show(info);
    // News comes every minute. The same buttons again would lose the keyboard's place.
    const listed = JSON.stringify(screen === 'packs' ? [waiting, halfOpen] : [store, sets, tickets, coins, this.showsCondition]);
    if (listed === this.listed) return;
    this.listed = listed;
    this.list.replaceChildren(...(screen === 'packs' ? this.packs(info) : [...store.lanes.map((lane) => this.forSale(lane, info)), ...this.coming(info)]));
  }

  private packs({ waiting, halfOpen, store }: HomeInfo) {
    const entries = pilesOf(waiting, store.lanes).map(({ set, packs }) => row(
      words(`${set.name}: ${packs.length} waiting`), button('Open a pack', () => void this.open({ kind: 'waiting', id: packs.at(-1)!.id })),
    ));
    if (!entries.length) entries.push(row(words('No packs left'), button('Get one in the store', () => void this.turnTo('store'))));
    return [...entries, ...halfOpen.map((o) => row(
      words(`${named(o)}: ${o.seen} of ${o.cards} cards seen`), button('Carry on', () => void this.open({ kind: 'half-open', id: o.id })),
    ))];
  }

  private forSale({ set, wrapper }: Lane, info: HomeInfo) {
    if (!wrapper) return row(words(`${set.name}: the next pack is on its way`));
    const pack = { set, wrapper, purchase: info.store.nextPurchase };
    const pay = (payment: Payment) => () => void sellPack(this.session, this.visits, this.ui, pack, payment, this.tell, this.tell);
    const buttons = { ticket: button('Use a ticket', pay('ticket')), coins: button(`Buy for ${info.store.coinPrice}`, pay('coins')) };
    offer(buttons, info);
    return row(words(named(pack)), buttons.ticket, buttons.coins);
  }

  /** What the hangers say. */
  private coming(info: HomeInfo) {
    return comingAfter(info).map(({ set, condition }) => {
      const isNext = !!condition.progress;
      if (isNext && !this.showsCondition) return row(words(`${set.name}: coming soon`), button('How far am I?', () => { this.showsCondition = true; this.tell(); this.ui.announce(inWords(condition)); }));
      return row(words(`${set.name}: ${isNext ? inWords(condition) : 'coming soon'}`));
    });
  }

  private tell = () => {
    if (this.isOnTab && this.screen !== 'collection' && this.session.home) this.showHome(this.session.home);
  };

  private async open(choice: Choice) {
    if (this.screen !== 'packs') return;
    this.screen = 'opening';
    this.ui.tabs.show(undefined);
    this.ui.say('Opening the pack');
    try {
      this.showCards(await this.session.open(choice));
    } catch (error) {
      console.error(error);
      this.screen = 'packs';
      this.ui.tabs.show('packs');
      this.tell();
      await this.visits.refresh();
    }
  }

  /** All cards at once, so the pack is finished right away. */
  private showCards(opened: OpenedPack) {
    const { ui } = this;
    this.screen = 'pack';
    this.session.finish(opened);
    ui.tint(opened.wrapper.tint);
    ui.title(`${opened.set.name}, ${opened.wrapper.name}`);
    ui.say(contents(opened.cards));
    const list = document.createElement('ol');
    list.append(...opened.cards.map(item));
    ui.flat.replaceChildren(list);
    ui.done.hidden = false;
    scrollTo(0, 0);
  }
}

function button(text: string, onClick: () => void) {
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = text;
  button.onclick = onClick;
  return button;
}

function row(...content: HTMLElement[]) {
  const li = document.createElement('li');
  li.append(...content);
  return li;
}

function words(text: string) {
  const words = document.createElement('span');
  words.textContent = text;
  return words;
}

const named = ({ set, wrapper }: Pick<OpenedPack, 'set' | 'wrapper'>) => `${set.name}, ${wrapper.name}`;

const inCoins = (n: number) => `${n} ${n === 1 ? 'coin' : 'coins'}`;

function contents(cards: CardInfo[]) {
  if (cards.every((c) => c.isNew)) return `${cards.length} cards, all new`;
  return `${cards.length} cards. The ones you had already gave ${inCoins(coinsFrom(cards))}`;
}

function item(card: CardInfo) {
  const li = document.createElement('li'), mark = document.createElement('p');
  mark.textContent = card.isNew ? 'New' : `+${inCoins(card.coins)}`;
  mark.classList.toggle('is-new', card.isNew);
  li.append(picture(card), mark);
  return li;
}

/** A set's name with how many of its cards there are, and its cards in order. */
function binder({ set, pockets }: BinderInfo) {
  const heading = document.createElement('h2'), list = document.createElement('ol');
  heading.textContent = `${set.name}: ${pockets.filter(({ owned }) => owned).length} of ${pockets.length}`;
  list.append(...pockets.map(pocket));
  return [heading, list];
}

function pocket({ number, name, rarity, owned }: Pocket) {
  const li = document.createElement('li'), about = document.createElement('p');
  about.textContent = [`${number}. ${name}`, rarity, ...(owned ? [pulls(owned)] : [])].join(' · ');
  about.classList.toggle('is-new', !!owned?.isNew);
  li.append(owned ? picture({ ...owned, name, number }) : missing(), about);
  return li;
}

function missing() {
  const empty = document.createElement('div');
  empty.className = 'missing';
  empty.textContent = 'Missing';
  return empty;
}

type Pictured = Pick<OwnedCard, 'image' | 'small' | 'type'> & { name: string; number: string };

function picture(card: Pictured) {
  if (!card.image || !card.small) return plain(card);
  const img = new Image(600, 825);
  img.srcset = `${card.small} 300w, ${card.image} 600w`;
  img.sizes = '(min-width: 900px) 200px, 30vw';
  img.alt = card.name;
  img.loading = 'lazy';
  img.onerror = () => img.replaceWith(plain(card));
  return img;
}

function plain(card: Pictured) {
  const face = document.createElement('div'), name = document.createElement('strong'), number = document.createElement('span');
  face.className = 'plain-card';
  face.style.setProperty('--type', typeColour(card.type));
  name.textContent = card.name;
  number.textContent = card.number;
  face.append(name, number);
  return face;
}
