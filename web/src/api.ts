// Mirrors openings.go, collection.go and notifications.go in internal/http, and Rarity the values in
// internal/catalogue/catalogue.go beside it. An image's URL is missing
// until the server has downloaded it.

export type Rarity = 'Common' | 'Uncommon' | 'Rare' | 'Rare Holo' | 'Rare Secret' | 'Rare Shining' | 'Basic Energy';

export type CardInfo = {
  id: string;
  number: string;
  name: string;
  rarity: Rarity;
  type: string;
  image?: string;
  small?: string;
  /** Where the foil shows. Only holos have one. */
  mask?: string;
  /** The player didn't have it before this pack. */
  isNew: boolean;
  /** What it gives as a duplicate, once the pack is finished. 0 for a new card. */
  coins: number;
};

export type SetInfo = { id: string; name: string };

export type WrapperInfo = { id: string; name: string; tint: string; front?: string; back?: string };

/** An opened pack. seen is how many of its cards were turned over. */
export type OpenedPack = {
  id: number;
  set: SetInfo;
  foil: string;
  cardBack?: string;
  wrapper: WrapperInfo;
  cards: CardInfo[];
  seen: number;
  finished: boolean;
};

/** A pack from the store that is still closed. */
export type WaitingPack = {
  id: number;
  set: SetInfo;
  wrapper: WrapperInfo;
  /** It is the first one of its set, which came when that was unlocked. */
  isGift: boolean;
};

export type HalfOpen = { id: number; set: SetInfo; wrapper: WrapperInfo; cardBack?: string; cards: number; seen: number };

/** How far the player is with a set. The store has a lane for the unlocked ones only. */
export type SetProgress = {
  set: SetInfo;
  /** How many of the needed cards were turned over. All of them unlock the next set. Only the server counts them. */
  seen: number;
  needed: number;
};

/** An unlocked set's peg in the store. */
export type Lane = {
  set: SetInfo;
  /** That of the pack in front. The page leaves it out from a purchase until the server says which one comes next. */
  wrapper?: WrapperInfo;
  /** The number of the last purchase from this lane, or 0. It changes with every pack that comes to the front, also if that looks the same. */
  lastPurchase: number;
};

/** A pack in front as the player sees it, with the number of the purchase that takes it. */
export type FrontPack = { set: SetInfo; wrapper: WrapperInfo; purchase: number };

export type Store = {
  /** The number to take the next pack with. */
  nextPurchase: number;
  /** What a pack costs without a ticket. */
  coinPrice: number;
  lanes: Lane[];
};

export type Payment = 'ticket' | 'coins';

/** How reading Todoist is going. */
export type Sync = {
  /** Missing until the first time. */
  syncedAt?: number;
  /** It has stopped working. */
  isStale: boolean;
};

/** What the player has, and what the store has. Times are the server's, in Unix milliseconds. */
export type HomeInfo = {
  now: number;
  nextTicketAt: number;
  /** The oldest comes first. */
  waiting: WaitingPack[];
  /** The oldest comes first. */
  halfOpen: HalfOpen[];
  tickets: number;
  coins: number;
  store: Store;
  /** Every set the server has, in the order that they unlock. */
  sets: SetProgress[];
  /** Missing if the server doesn't read Todoist. */
  sync?: Sync;
};

/** A set that the server knows, in the collection. */
export type ShelvedSet = SetInfo & {
  /** How many cards the set has, and how many of them the player has. */
  cards: number;
  owned: number;
  /** Whether the player may look into its binder. */
  canOpen: boolean;
  /** That of its binder. */
  colour: string;
  logo?: string;
};

export type CollectionInfo = {
  sets: ShelvedSet[];
  /** The sets' icons by the set's ID, also for sets that the server doesn't know yet. */
  symbols: Record<string, string>;
};

/** What only a card that the player has seen tells. */
export type OwnedCard = {
  id: string;
  type: string;
  image?: string;
  small?: string;
  mask?: string;
  /** How often it was pulled. */
  count: number;
  /** The day of the first time, as yyyy-mm-dd. */
  firstOn: string;
  /** The first one was in the pack that was finished last. A CardInfo may say otherwise, because it counts copies that are still face down in other packs. */
  isNew: boolean;
};

/** A card's place in the binder, which is empty without owned. */
export type Pocket = { number: string; name: string; rarity: Rarity; owned?: OwnedCard };

/** A set's binder, with a pocket for each of its cards in the order of their numbers. */
export type BinderInfo = { set: SetInfo; foil: string; cardBack?: string; pockets: Pocket[] };

/** Where and how to reach a device with notifications, as its browser gives it. */
export type SubscriptionInfo = { endpoint: string; keys: { p256dh: string; auth: string } };

/** What the push service made of a test message. reason is its word for why it didn't take it, if it gave one. */
export type TestOutcome = { isTaken: boolean; reason?: string };

/** Packs of the same design look the same from outside. */
export const designOf = ({ set, wrapper }: { set: SetInfo; wrapper: WrapperInfo }) => `${set.id} ${wrapper.id}`;

/** What the pack's duplicates gave together. */
export const coinsFrom = (cards: CardInfo[]) => cards.reduce((sum, card) => sum + card.coins, 0);

export const isHolo = (card: CardInfo) => !!card.mask;

/** The server refused. code says why, if the server did. */
export class RefusedError extends Error {
  code?: string;

  constructor(message: string, code?: string) {
    super(message);
    this.code = code;
  }
}

async function call(method: 'GET' | 'PUT' | 'POST' | 'DELETE', path: string, body?: object, patience = 15_000) {
  const response = await fetch(path, {
    method,
    headers: body && { 'Content-Type': 'application/json' },
    body: body && JSON.stringify(body),
    // Progress still arrives if the page is closed right after a card is turned.
    keepalive: method !== 'GET',
    signal: AbortSignal.timeout(patience),
  });
  if (response.ok) return response;
  const { error } = await response.json().catch(() => ({}));
  throw new RefusedError(`${method} ${path} failed with status ${response.status}`, error);
}

export const fetchHome = async (): Promise<HomeInfo> => (await call('GET', '/api/home')).json();

export const fetchCollection = async (): Promise<CollectionInfo> => (await call('GET', '/api/collection')).json();

export const fetchBinder = async (set: string): Promise<BinderInfo> => (await call('GET', `/api/collection/${set}`)).json();

/**
 * Takes the pack in front of a set's lane, as the purchase with this number. Asking again gives the same pack, which may be open by then.
 * If the number took a pack of another set, the server refuses with the code 'taken'.
 */
export const takePack = async (purchase: number, set: string, payment: Payment): Promise<WaitingPack> => (await call('PUT', `/api/purchases/${purchase}`, { set, payment })).json();

/** Opens a waiting pack. One that is open already is returned as it is. */
export const openPack = async (id: number): Promise<OpenedPack> => (await call('PUT', `/api/packs/${id}/opening`)).json();

export const fetchOpening = async (id: number): Promise<OpenedPack> => (await call('GET', `/api/packs/${id}/opening`)).json();

export const saveSeen = async (id: number, seen: number) => void (await call('PUT', `/api/packs/${id}/opening/seen`, { seen }));

export const saveFinished = async (id: number) => void (await call('PUT', `/api/packs/${id}/opening/finished`));

/** The key to subscribe to notifications with. Undefined if the server sends none. */
export const fetchNotificationKey = async (): Promise<string | undefined> => (await (await call('GET', '/api/notifications/key')).json()).publicKey;

/** Doing it again changes nothing. */
export const saveSubscription = async (subscription: SubscriptionInfo) => void (await call('PUT', '/api/notifications/subscription', subscription));

export const removeSubscription = async (endpoint: string) => void (await call('DELETE', '/api/notifications/subscription', { endpoint }));

/**
 * Has the server send this device a message in 10 seconds, also if the page is closed by then. It answers when that is done, within
 * 30 seconds. It refuses with the code 'not_subscribed' if it doesn't know the device, 'test_underway',
 * or 'no_answer' if the push service didn't answer.
 */
export const testNotification = async (endpoint: string): Promise<TestOutcome> => (await call('POST', '/api/notifications/test', { endpoint }, 35_000)).json();
