import assert from 'node:assert/strict';
import { afterEach, beforeEach, test } from 'node:test';
import type { HalfOpen, OpenedPack, Payment, WaitingPack } from './api.ts';
import { Session } from './session.ts';

const SET = { id: 'base1', name: 'Base Set' };
const design = (id: string) => ({ id, name: id, tint: '#000000' });
const pack = (id: number, of = 'charizard'): WaitingPack => ({ id, set: SET, wrapper: design(of), isGift: false });

/** A server whose answers can be broken, or held back until release() is called. */
class FakeServer {
  waiting = [pack(1), pack(2), pack(3)];
  halfOpen: HalfOpen[] = [];
  finished: number[] = [];
  /** The packs that were taken, in the order of their purchases. */
  taken: WaitingPack[] = [];
  front = 'venusaur';
  tickets = 5;
  balance = 600;
  /** Every pack holds a new card, and ten duplicates that give 2 coins each. */
  cards = [{ isNew: true, coins: 0 }, ...Array(10).fill({ isNew: false, coins: 2 })];
  /** What goes wrong with the next requests to open a pack. */
  trouble: ('lost before' | 'lost after')[] = [];
  failsSaves = false;
  /** Saves wait for this before they arrive. */
  slowSaves?: Promise<void>;
  held?: Promise<void>;
  release = () => {};

  sell(payment: Payment) {
    const sold = pack(101 + this.taken.length, this.front);
    this.taken.push(sold);
    this.waiting.push(sold);
    if (payment === 'ticket') this.tickets--;
    else this.balance -= 60;
    this.front = 'blastoise';
  }

  lane() {
    const lastPurchase = Math.max(0, ...this.taken.map(({ set }, i) => (set.id === SET.id ? i + 1 : 0)));
    return { set: SET, wrapper: design(this.front), lastPurchase };
  }

  hold() {
    this.held = new Promise((done) => { this.release = done; });
  }

  fetch = async (path: string, { method, body }: { method: string; body?: string }) => {
    const json = (answer: object, status = 200) => new Response(JSON.stringify(answer), { status });
    if (path === '/api/home') {
      const answer = {
        now: 0, nextTicketAt: 1, waiting: [...this.waiting], halfOpen: [...this.halfOpen], tickets: this.tickets, coins: this.balance,
        store: { nextPurchase: this.taken.length + 1, coinPrice: 60, lanes: [this.lane()] },
        sets: [{ set: SET, seen: 0, needed: 64 }],
      };
      await this.held;
      return json(answer);
    }
    if (path.startsWith('/api/purchases/')) {
      const trouble = this.trouble.shift(), number = Number(path.split('/')[3]);
      await this.held;
      if (trouble === 'lost before') throw new TypeError('the connection broke');
      if (number <= this.taken.length && this.taken[number - 1].set.id !== JSON.parse(body!).set) return json({ error: 'taken' }, 409);
      if (number === this.taken.length + 1) this.sell(JSON.parse(body!).payment);
      if (trouble === 'lost after') throw new TypeError('the connection broke');
      return json(this.taken[number - 1]);
    }
    const [, , , key, , what] = path.split('/'), id = Number(key);
    if (what) {
      if (this.failsSaves) throw new TypeError('the connection broke');
      await this.slowSaves;
      if (what === 'finished') {
        if (this.halfOpen.some((o) => o.id === id)) this.balance += 20;
        this.halfOpen = this.halfOpen.filter((o) => o.id !== id);
      } else this.halfOpen = this.halfOpen.map((o) => (o.id === id ? { ...o, seen: JSON.parse(body!).seen } : o));
      return new Response(null, { status: 204 });
    }
    const trouble = method === 'PUT' && this.trouble.shift();
    if (trouble === 'lost before') throw new TypeError('the connection broke');
    if (this.finished.includes(id)) return json({ id, cards: this.cards, seen: 11, finished: true });
    if (method === 'PUT' && this.waiting.some((w) => w.id === id)) {
      const opened = this.waiting.find((w) => w.id === id)!;
      this.waiting = this.waiting.filter((w) => w.id !== id);
      this.halfOpen.push({ ...opened, cards: 11, seen: 0 });
    }
    if (trouble === 'lost after') throw new TypeError('the connection broke');
    const { cards: _, ...rest } = this.halfOpen.find((o) => o.id === id)!;
    return json({ ...rest, foil: 'starlight', cards: this.cards, finished: false } satisfies Omit<OpenedPack, 'cards'> & { cards: object[] });
  };
}

const realFetch = globalThis.fetch, { warn, error } = console;
let server: FakeServer, session: Session;
beforeEach(async () => {
  server = new FakeServer();
  globalThis.fetch = server.fetch as unknown as typeof fetch;
  console.warn = console.error = () => {};
  session = new Session();
  await session.refresh();
});
afterEach(() => { globalThis.fetch = realFetch; Object.assign(console, { warn, error }); });

/** The oldest waiting pack. */
const next = () => ({ kind: 'waiting', id: session.home!.waiting[0].id }) as const;
const ids = (packs: WaitingPack[]) => packs.map(({ id }) => id);
/** What the store shows in front right now. */
const front = () => {
  const { lanes: [{ set, wrapper }], nextPurchase: purchase } = session.home!.store;
  return { set, wrapper: wrapper!, purchase };
};
const take = (payment: Payment = 'ticket') => session.take(front(), payment);
const known = () => [session.home?.waiting.length, session.home?.halfOpen.map((o) => o.seen)];

test('home follows an opening without asking the server', async () => {
  const pack = await session.open(next());
  assert.deepEqual(known(), [2, [0]]);
  session.see(pack, 4);
  assert.deepEqual(known(), [2, [4]]);
  session.finish(pack);
  assert.deepEqual(known(), [2, []]);
  await session.refresh();
  assert.deepEqual(known(), [2, []]);
});

test('home shows progress that could not be saved, until the server says otherwise', async () => {
  const pack = await session.open(next());
  server.failsSaves = true;
  session.see(pack, 4);
  session.finish(pack);
  assert.deepEqual(known(), [2, []]);
  await session.refresh();
  assert.deepEqual(known(), [2, [0]]);
});

test('carrying on uses no waiting pack', async () => {
  session.see(await session.open(next()), 3);
  const id = session.home!.halfOpen[0].id;
  assert.equal((await session.open({ kind: 'half-open', id })).seen, 3);
  assert.deepEqual(known(), [2, [3]]);
});

for (const [how, spoil] of Object.entries({
  'has failed': () => { server.failsSaves = true; },
  'is still on its way': () => { server.slowSaves = new Promise(() => {}); },
})) {
  test(`carrying on doesn't go back to a card whose save ${how}`, async () => {
    const pack = await session.open(next());
    session.see(pack, 4);
    await session.refresh();
    spoil();
    session.see(pack, 5);
    assert.equal((await session.open({ kind: 'half-open', id: pack.id })).seen, 5);
    assert.deepEqual(known(), [2, [5]]);
  });
}

const balance = () => session.home?.coins;

test('home has the coins of duplicates once their pack is finished, and only once', async () => {
  const pack = await session.open(next());
  session.see(pack, 11);
  await session.open({ kind: 'half-open', id: pack.id });
  assert.equal(balance(), 600);
  session.finish(pack);
  session.finish(pack);
  assert.equal(balance(), 620);
  await session.refresh();
  assert.equal(balance(), 620);
});

test('coins of a pack whose finish was lost come once it is finished again', async () => {
  const pack = await session.open(next());
  server.failsSaves = true;
  session.finish(pack);
  await session.refresh();
  assert.equal(balance(), 600);
  server.failsSaves = false;
  session.finish(await session.open({ kind: 'half-open', id: pack.id }));
  await session.refresh();
  assert.equal(balance(), 620);
});

test('a purchase waits until the coins it needs are saved', async () => {
  server.balance = 50;
  await session.refresh();
  const pack = await session.open(next());
  let arrive = () => {};
  server.slowSaves = new Promise((done) => { arrive = done; });
  session.finish(pack);
  assert.equal(session.canPay('coins'), true);
  const taking = take('coins');
  await new Promise((done) => setTimeout(done));
  assert.equal(server.taken.length, 0);
  arrive();
  assert.equal(await taking, true);
  assert.equal(server.taken.length, 1);
});

test('progress that could not be saved is sent again when the pack is taken up', async () => {
  const pack = await session.open(next());
  server.failsSaves = true;
  session.see(pack, 5);
  server.failsSaves = false;
  await session.open({ kind: 'half-open', id: pack.id });
  await session.refresh();
  assert.deepEqual(known(), [2, [5]]);
});

test('after a failure the same pack is asked for again', async () => {
  server.trouble = ['lost before', 'lost after'];
  await assert.rejects(session.open(next()));
  await session.refresh();
  assert.deepEqual(known(), [3, []]);
  await assert.rejects(session.open(next()));
  await session.open(next());
  assert.deepEqual(known(), [2, [0]]);
  assert.deepEqual(ids(server.waiting), [2, 3]);
});

test('a pack that turns out to be open is not asked for again', async () => {
  server.trouble = ['lost after'];
  await assert.rejects(session.open(next()));
  await session.refresh();
  assert.deepEqual(known(), [2, [0]]);
  assert.equal(session.trouble, '');
  await session.open(next());
  assert.deepEqual(known(), [1, [0, 0]]);
});

test('an answer from before an opening is dropped', async () => {
  server.hold();
  const late = session.refresh();
  const pack = await session.open(next());
  session.see(pack, 2);
  server.release();
  assert.equal(await late, undefined);
  assert.deepEqual(known(), [2, [2]]);
});

test('a pack that another device left halfway is carried on with', async () => {
  const stack = next();
  await session.open(stack);
  server.halfOpen[0].seen = 6;
  // This page still thinks that the pack is waiting.
  const stale = new Session();
  stale.home = { ...session.home!, waiting: [pack(1), pack(2), pack(3)], halfOpen: [] };
  assert.equal((await stale.open(stack)).seen, 6);
  assert.deepEqual(ids(stale.home.waiting), [2, 3]);
});

test('a pack that another device finished is told from a failure', async () => {
  server.waiting = [pack(2), pack(3)];
  server.finished = [1];
  const why = () => session.open(next()).then(() => '', () => session.trouble);
  assert.match(await why(), /another device/);
  assert.deepEqual(known(), [2, []]);
  server.trouble = ['lost before'];
  assert.match(await why(), /again/);
});

test('the pack that was in front waits right after it is taken, and is paid for', async () => {
  const wants = { ticket: [4, 600], coins: [4, 540] };
  for (const payment of ['ticket', 'coins'] as const) {
    const { wrapper } = front();
    assert.equal(await take(payment), true);
    assert.deepEqual(session.home!.waiting.at(-1)!.wrapper, wrapper);
    assert.deepEqual([session.home!.tickets, session.home!.coins], wants[payment]);
    // Only the server knows what comes to the front.
    assert.deepEqual(session.home!.store.lanes, [{ set: SET, lastPurchase: server.taken.length }]);
    const before = session.home!;
    await session.refresh();
    assert.deepEqual(session.home, { ...before, store: { ...before.store, lanes: [server.lane()] } });
  }
});

test('a double press takes one pack', async () => {
  server.hold();
  const both = Promise.all([take(), take()]);
  server.release();
  assert.deepEqual(await both, [true, false]);
  assert.equal(server.taken.length, 1);
});

test('trying again after a failure takes no second pack', async () => {
  server.trouble = ['lost before', 'lost after'];
  const lane = front();
  for (const isTaken of [false, false, true]) {
    assert.equal(await session.take(lane, 'ticket'), isTaken);
    assert.equal(!!session.trouble, !isTaken);
  }
  assert.deepEqual([server.taken.length, server.tickets, session.home!.tickets], [1, 4, 4]);
});

test('a purchase whose answer was lost is said to have worked once home shows it', async () => {
  server.trouble = ['lost before'];
  await take();
  await session.refresh();
  assert.match(session.trouble, /again/);
  server.trouble = ['lost after'];
  await take();
  await session.refresh();
  assert.match(session.trouble, /worked after all/);
  assert.deepEqual([server.taken.length, session.home?.waiting.length], [1, 4]);
});

test('a purchase that never arrived is not said to have worked because an older pack is back', async () => {
  const pack = await session.open(next());
  server.failsSaves = true;
  session.finish(pack);
  server.trouble = ['lost before'];
  await take();
  await session.refresh();
  assert.deepEqual(known(), [2, [0]]);
  assert.match(session.trouble, /didn’t work/);
});

test('the pack on screen is the one that is bought, although home knows of a newer one', async () => {
  const shown = front();
  // Another device takes it, and the page hasn't drawn the next one yet.
  server.sell('ticket');
  await session.refresh();
  assert.notEqual(front().wrapper.id, shown.wrapper.id);
  assert.equal(await session.take(shown, 'ticket'), true);
  assert.deepEqual([server.taken.length, server.tickets, session.home!.tickets, ids(session.home!.waiting)], [1, 4, 4, [1, 2, 3, 101]]);
});

test('trying again after a lost answer pays once, although home knows that it worked', async () => {
  const shown = front();
  server.trouble = ['lost after'];
  assert.equal(await session.take(shown, 'ticket'), false);
  await session.refresh();
  assert.equal(await session.take(shown, 'ticket'), true);
  assert.deepEqual([server.taken.length, session.home!.tickets, session.home!.waiting.length], [1, 4, 4]);
});

test('a pack that another device took is told from a failure', async () => {
  server.taken = [{ ...pack(9), set: { id: 'jungle', name: 'Jungle' } }];
  assert.equal(await take(), false);
  assert.match(session.trouble, /another device\. Try it again/);
  const { tickets } = server;
  server.tickets = 0;
  await session.refresh();
  assert.match(session.trouble, /another device$/);
  server.tickets = tickets;
  await session.refresh();
  assert.equal(await take(), true);
  assert.equal(session.trouble, '');
});

for (const payment of ['ticket', 'coins'] as const) {
  test(`without enough to pay with ${payment} nothing is asked for, and a purchase that failed for that is no trouble`, async () => {
    server.trouble = ['lost before'];
    await take(payment);
    if (payment === 'ticket') server.tickets = 0;
    else server.balance = 59;
    await session.refresh();
    assert.equal(session.trouble, '');
    assert.equal(session.canPay(payment), false);
    assert.equal(session.canPay(payment === 'ticket' ? 'coins' : 'ticket'), true);
    assert.equal(await take(payment), false);
    assert.equal(server.taken.length, 0);
  });
}

test('only what the player tried last can be trouble', async () => {
  server.trouble = ['lost before', 'lost before', 'lost before'];
  await assert.rejects(session.open(next()));
  assert.match(session.trouble, /didn’t open/);
  await take();
  assert.match(session.trouble, /didn’t work/);
  await assert.rejects(session.open(next()));
  assert.match(session.trouble, /didn’t open/);
  const taking = take();
  // Gone while the next try is on its way, so that the same words again are noticed.
  assert.equal(session.trouble, '');
  await taking;
  await session.refresh();
  assert.equal(session.trouble, '');
});

test('it is saving for as long as anything is on its way', async () => {
  assert.equal(session.isSaving, false);
  server.hold();
  const buying = take();
  assert.equal(session.isSaving, true);
  server.release();
  await buying;
  assert.equal(session.isSaving, false);
  const opening = session.open(next());
  assert.equal(session.isSaving, true);
  const pack = await opening;
  assert.equal(session.isSaving, false);
  let arrive = () => {};
  server.slowSaves = new Promise((done) => { arrive = done; });
  session.see(pack, 4);
  assert.equal(session.isSaving, true);
  arrive();
  await new Promise((done) => setTimeout(done));
  assert.equal(session.isSaving, false);
});
