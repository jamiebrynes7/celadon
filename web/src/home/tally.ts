import { clamp } from '../easing.ts';

/** Milliseconds: how long both numbers stand still first, how long each coin takes, and the least and most for all of them. */
const HOLD = 750, COIN = 55, SHORTEST = 350, LONGEST = 1600;

/** How many of the coins have moved to the balance after this many milliseconds. */
export const movedAfter = (ms: number, coins: number) => Math.floor(coins * clamp((ms - HOLD) / clamp(coins * COIN, SHORTEST, LONGEST), 0, 1));
