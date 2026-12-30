import { RefusedError, coinsFrom, fetchBinder, fetchCollection, fetchHome, fetchOpening, openPack, saveFinished, saveSeen, takePack, type BinderInfo, type CollectionInfo, type FrontPack, type HomeInfo, type OpenedPack, type Payment } from './api.ts';
import type { Choice } from './home/choice.ts';
import { canAfford } from './store/payment.ts';

/** The pack was finished on another device, and this page didn't know. */
export class FinishedError extends Error {}

/** The shelf, and the binders that can be opened by the ID of their set. */
export type Shelf = CollectionInfo & { binders: Map<string, BinderInfo> };

/** What the player has and does, as far as this page knows, and how that reaches the server. */
export class Session {
  /** Kept up to date by the page's own doings, so it is right even while the server can't be reached. Only which pack comes to the front of a lane waits for the server. */
  home?: HomeInfo;
  private isOpening = false;
  private isBuying = false;
  /** Says what to tell the player about the latest failure, which home may show to be over. */
  private failed?: (home?: HomeInfo) => string;
  private saves: Promise<void>[] = [];
  /** Changes whenever an answer about home that is still on its way would be out of date. */
  private version = 0;
  /** What was last known to be in the collection. */
  shelf?: Shelf;
  private shelfVersion = 0;

  /** Whether something the player did is still on its way to the server. */
  get isSaving() {
    return this.isOpening || this.isBuying || this.saves.length > 0;
  }

  /** Asks the server for home. Resolves to undefined if the answer came too late to be right. */
  async refresh(): Promise<HomeInfo | undefined> {
    const version = ++this.version;
    // Otherwise home could still show an opening as it was before the last save.
    await Promise.all(this.saves);
    const home = await fetchHome();
    if (version !== this.version || this.isOpening) return undefined;
    this.home = home;
    return home;
  }

  /** Asks the server for the collection. Resolves to undefined if a later call has overtaken it. */
  async refreshShelf(): Promise<Shelf | undefined> {
    const version = ++this.shelfVersion;
    // Cards that were just turned over belong in it.
    await Promise.all(this.saves);
    const collection = await fetchCollection();
    const binders = await Promise.all(collection.sets.filter((set) => set.canOpen).map(async ({ id }) => [id, await fetchBinder(id)] as const));
    if (version !== this.shelfVersion) return undefined;
    this.shelf = { ...collection, binders: new Map(binders) };
    return this.shelf;
  }

  /** Opens a waiting pack or returns to a half-open one. Trying again after a failure asks for the same pack. */
  async open(choice: Choice): Promise<OpenedPack> {
    this.isOpening = true;
    this.clearTrouble();
    try {
      const opened = choice.kind === 'waiting' ? await openPack(choice.id) : await fetchOpening(choice.id);
      // The last card's save may have failed, or still be on its way.
      const known = this.home?.halfOpen.find((o) => o.id === opened.id)?.seen ?? 0;
      if (known > opened.seen) {
        opened.seen = known;
        this.save(saveSeen(opened.id, known));
      }
      this.remember(opened);
      if (opened.finished) throw new FinishedError('the pack is finished already');
      return opened;
    } catch (error) {
      const canRetry = choice.kind === 'waiting' && !(error instanceof FinishedError);
      this.failed = (home) => (canRetry && home && !home.waiting.some((w) => w.id === choice.id) ? '' : whyNot(error));
      throw error;
    } finally {
      this.isOpening = false;
    }
  }

  /** Whether the player has what a pack costs. During a purchase the answer is no longer about what they see. */
  canPay(payment: Payment) {
    return !!this.home && canAfford(this.home, payment) && !this.isBuying;
  }

  /**
   * Takes a pack in front. Resolves to whether the server confirmed it, and home has it then. The purchase is the one
   * the player was shown, even if home knows of newer ones, so that they get the pack they saw or none.
   * After a failure, trying again asks for the same purchase. Without canPay it does nothing.
   */
  async take({ set, purchase }: FrontPack, payment: Payment) {
    if (!this.home || !this.canPay(payment)) return false;
    const { coinPrice } = this.home.store;
    this.isBuying = true;
    this.clearTrouble();
    try {
      // Coins of a pack that was just finished are only there once that is saved.
      await Promise.all(this.saves);
      const pack = await takePack(purchase, set.id, payment);
      this.changeHome((home) => (home.store.nextPurchase > purchase ? home : {
        ...home,
        tickets: home.tickets - (payment === 'ticket' ? 1 : 0),
        coins: home.coins - (payment === 'coins' ? coinPrice : 0),
        waiting: [...home.waiting, pack],
        store: { ...home.store, nextPurchase: purchase + 1, lanes: home.store.lanes.map((l) => (l.set.id === set.id ? { set, lastPurchase: purchase } : l)) },
      }));
      return true;
    } catch (error) {
      console.error(error);
      const isTaken = error instanceof RefusedError && error.code === 'taken';
      this.failed = (home) => {
        const canRetry = !home || canAfford(home, payment);
        if (isTaken) return `The store changed on another device${canRetry ? '. Try it again' : ''}`;
        if (home?.store.lanes.some((l) => l.set.id === set.id && l.lastPurchase >= purchase)) return 'It worked after all. The pack is under Packs';
        return canRetry ? 'That didn’t work. Try it again' : '';
      };
      return false;
    } finally {
      this.isBuying = false;
    }
  }

  /** What to tell the player about what they tried last, until they try something else. It may turn out to have worked. */
  get trouble() {
    return this.failed?.(this.home) ?? '';
  }

  clearTrouble() {
    this.failed = undefined;
  }

  /** The first count cards are turned over. If saving fails, the next card's save covers it. */
  see(opened: OpenedPack, count: number) {
    opened.seen = Math.max(opened.seen, count);
    this.remember(opened);
    this.save(saveSeen(opened.id, opened.seen));
  }

  /** The summary is reached. If saving fails, the pack is half-open again once the server says so. */
  finish(opened: OpenedPack) {
    opened.finished = true;
    this.remember(opened);
    this.save(saveFinished(opened.id));
  }

  private remember({ id, set, wrapper, cardBack, cards, seen, finished }: OpenedPack) {
    this.changeHome((home) => {
      const now = { id, set, wrapper, cardBack, cards: cards.length, seen };
      const isListed = home.halfOpen.some((o) => o.id === id);
      const halfOpen = finished ? home.halfOpen.filter((o) => o.id !== id)
        : isListed ? home.halfOpen.map((o) => (o.id === id ? now : o))
        : [...home.halfOpen, now];
      // The server pays for the duplicates as the pack is finished, so while home still had it, the balance was without them.
      const earned = finished && (isListed || home.waiting.some((w) => w.id === id)) ? coinsFrom(cards) : 0;
      return { ...home, coins: home.coins + earned, waiting: home.waiting.filter((w) => w.id !== id), halfOpen };
    });
  }

  private changeHome(change: (home: HomeInfo) => HomeInfo) {
    this.version++;
    if (this.home) this.home = change(this.home);
  }

  /** Nothing on screen waits for a save. */
  private save(save: Promise<void>) {
    const settled = save
      .catch((error) => console.warn('saving progress failed', error))
      .finally(() => { this.saves = this.saves.filter((s) => s !== settled); });
    this.saves.push(settled);
  }
}

/** Why a pack didn't open, for the player. */
const whyNot = (error: unknown) => (error instanceof FinishedError
  ? 'You finished that pack on another device'
  : 'The pack didn’t open. Try it again');
