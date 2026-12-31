import type { Page } from './page.ts';

export type Scene = {
  /** Of its pictures. Before and after a change they pair by it, so it stays the same. */
  name: string;
  /** What its pictures show. */
  about: string;
  /** The game without WebGL has nothing like it. */
  needsWebGL?: boolean;
  /** Plays the game and takes the pictures. It waits for what each one shall show, and never for a guessed time. */
  play(page: Page): Promise<void>;
};

const says = (page: Page, text: string) => page.until(`the words “${text}”`, (text) => document.getElementById('hint')!.textContent!.startsWith(text), text);

/** Waits for the mark that a card gets once it's turned over: new, or its coins. */
const marked = (page: Page) => page.until('the card to be marked', () => !!document.getElementById('mark')!.textContent);

/** Opens the pack on top, up to its first card, which is still face down. */
async function openPack(page: Page) {
  await page.tap('#piles button');
  await says(page, 'Tap to turn it over');
  await page.still();
}

const isSummary = (page: Page) => page.until('the summary', () => !document.getElementById('done')!.hidden && document.getElementById('hint')!.textContent!.includes('to look closer'));

/** Leaves the summary, and waits until the pack's coins are counted. */
async function leaveSummary(page: Page) {
  await page.tap('#done');
  await page.until('a tab', () => document.body.dataset.tab);
  await page.until('the coins to be counted', () => document.getElementById('coins-gain')!.hidden);
  await page.still();
}

/** Opens a binder by its place on the shelf. */
async function openBinder(page: Page, place: number) {
  await page.turnTo('collection');
  await page.tap(`#spines button:nth-child(${place})`);
  await page.until('the binder', () => !document.getElementById('open-binder')!.hidden);
  await page.still();
}

/** The list opens a pack all at once. */
async function playFlatPack(page: Page) {
  await page.shoot('packs');
  await page.tap('#flat li button');
  await page.until('the cards', () => !document.getElementById('done')!.hidden);
  await page.still();
  await page.shoot('cards');
  await page.tap('#done');
  await page.until('the tab', () => document.body.dataset.tab === 'packs');
  await page.still();
  await page.shoot('packs-after');
}

export const scenes: Scene[] = [
  {
    name: 'packs',
    about: 'The Packs tab with three packs to open',
    async play(page) {
      await page.start('packs');
      await page.shoot();
    },
  },
  {
    name: 'piles',
    about: 'The Packs tab with a pile of each set and two half-open packs',
    async play(page) {
      await page.start('piles');
      await page.shoot();
    },
  },
  {
    name: 'empty-table',
    about: 'The Packs tab without a pack',
    async play(page) {
      await page.start('store');
      await page.shoot();
    },
  },
  {
    name: 'store',
    about: 'The Store tab with tickets and coins to spend',
    async play(page) {
      await page.start('store');
      await page.turnTo('store');
      await page.shoot();
    },
  },
  {
    name: 'collection',
    about: 'The Collection tab with a complete, a nearly complete and a new binder',
    async play(page) {
      await page.start('binders');
      await page.turnTo('collection');
      await page.shoot();
    },
  },
  {
    name: 'settings',
    about: 'The settings page',
    async play(page) {
      await page.start('packs');
      await page.tap('#gear');
      await page.until('the settings page', () => document.querySelector<HTMLDialogElement>('#settings')!.open);
      await page.still();
      await page.shoot();
    },
  },
  {
    name: 'settings-todoist-broken',
    about: 'The settings page while Todoist can’t be read',
    async play(page) {
      await page.start('packs');
      await page.todoist('break');
      await page.tap('#gear');
      await page.until('the warning', () => document.querySelector('#todoist.is-stale')?.checkVisibility());
      await page.still();
      await page.shoot();
    },
  },
  {
    name: 'half-open',
    about: 'The Packs tab with a pack to carry on with',
    async play(page) {
      await page.start('half-open');
      await page.shoot();
    },
  },
  {
    name: 'binder',
    about: 'The open binder of Jungle, at its first page',
    needsWebGL: true,
    async play(page) {
      await page.start('binders');
      await openBinder(page, 2);
      await page.shoot();
    },
  },
  {
    name: 'held-card',
    about: 'A holo of Base Set held up from its binder',
    needsWebGL: true,
    async play(page) {
      await page.start('binders');
      await openBinder(page, 1);
      await page.tap('#pockets button:nth-child(4)');
      await page.until('the card', () => !document.getElementById('held')!.hidden);
      await page.still();
      await page.shoot();
    },
  },
  {
    name: 'pack',
    about: 'A whole pack, from the first tap to the summary and back',
    async play(page) {
      await page.start('packs');
      if (page.isFlat) return playFlatPack(page);
      await page.shoot('packs');
      await page.tap('#piles button');
      // Nothing tells how far the ball is. It shuts after about 1.5 seconds, and lies still for a moment before it wobbles.
      await page.pause(1500);
      await page.shoot('ball');
      await says(page, 'Tap to turn it over');
      await page.still();
      await page.shoot('face-down');
      for (let card = 1; card < 11; card++) {
        await page.tap();
        await marked(page);
        await page.still();
        await page.shoot(`card-${card}`);
        await page.flick();
        // The next tap needn't wait until the card is out of view.
        await says(page, card < 10 ? `${card + 1} of 11` : 'Last card');
      }
      await page.still();
      await page.shoot('last-face-down');
      await page.tap();
      await marked(page);
      await page.still();
      await page.shoot('last-card');
      await page.tap();
      await isSummary(page);
      await page.still();
      await page.shoot('summary');
      await leaveSummary(page);
      await page.shoot('packs-after');
    },
  },
  {
    name: 'unlock',
    about: 'Jungle arrives in the store after the pack that completes Base Set',
    needsWebGL: true,
    async play(page) {
      await page.start('before-jungle');
      await openPack(page);
      await page.tap('#skip');
      await isSummary(page);
      await page.still();
      await page.shoot('summary');
      await page.tap('#done');
      await page.until('the gift', () => document.querySelector('#pegs button[aria-label="Take the Jungle gift pack"]'));
      // It swings onto its peg and then stirs for as long as it hangs there, so it's never quite still.
      await page.pause(3000);
      await page.shoot('gift');
    },
  },
];
