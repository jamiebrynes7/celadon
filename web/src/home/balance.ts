import { isCalm } from '../calm.ts';
import { movedAfter } from './tally.ts';

/** A number of coins or tickets in the corner. */
export class Balance {
  private amount: HTMLElement;
  private gain: HTMLElement;
  private balance?: number;
  private countsNext = false;
  /** Coins that are being added one by one, on top of from. */
  private tally?: { from: number; coins: number; since: number };

  constructor(amount: HTMLElement, gain: HTMLElement) {
    this.amount = amount;
    this.gain = gain;
  }

  /** If the next balance is higher, the difference is added one by one, for all to see. */
  countNext() {
    this.countsNext = true;
  }

  show(balance: number) {
    const { balance: before, countsNext, tally } = this;
    this.balance = balance;
    this.countsNext = false;
    if (before === balance) return;
    if (countsNext && before !== undefined && balance > before && !isCalm()) return this.start(before, balance - before);
    // Coins that come in during a tally are added at its end. Spent ones can't wait.
    if (tally && balance > tally.from + tally.coins) return;
    this.settle(before !== undefined);
  }

  private start(from: number, coins: number) {
    const isRunning = !!this.tally;
    this.tally = { from, coins, since: performance.now() };
    this.gain.hidden = false;
    this.gain.animate([{ opacity: 0, transform: 'translateY(-14px)' }, { opacity: 1, transform: 'none' }], { duration: 350, easing: 'ease-out' });
    this.write(0);
    if (!isRunning) requestAnimationFrame(this.step);
  }

  private step = (now: number) => {
    const { tally } = this;
    if (!tally) return;
    const moved = movedAfter(now - tally.since, tally.coins);
    if (moved === tally.coins) return this.settle(true);
    this.write(moved);
    requestAnimationFrame(this.step);
  };

  private write(moved: number) {
    const { from, coins } = this.tally!;
    this.amount.textContent = String(from + moved);
    this.gain.textContent = `+${coins - moved}`;
  }

  private settle(pops: boolean) {
    this.tally = undefined;
    this.gain.hidden = true;
    this.amount.textContent = String(this.balance);
    if (pops && !isCalm()) this.amount.animate([{ transform: 'scale(1.5)' }, { transform: 'none' }], { duration: 450, easing: 'ease-out' });
  }
}
