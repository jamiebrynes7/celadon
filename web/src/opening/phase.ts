import type { Vector3 } from 'three';
import type { Outcome, Press } from '../gestures.ts';

/** A press that moves something other than the tilt, for as long as it lasts. */
export interface Hold {
  move(press: Press, at: Vector3): void;
  /** cancelled if the system took the finger away, as for a phone call. */
  release(cancelled: boolean): void;
}

/** Home, or one part of an opening. It has the screen to itself until the next one starts. */
export interface Phase {
  /** Moves everything on by dt seconds. */
  step(dt: number): void;
  /** Claims a press that starts at this point. An unclaimed one tilts the cards. */
  hold?(at: Vector3): Hold | undefined;
  /** The mouse is over this point. Returns how it looks if there is something to take or press. */
  /** The mouse is there, or nowhere. */
  hover?(at?: Vector3): 'grab' | 'pointer' | undefined;
  /** The mouse wheel or trackpad moved by this many pixels. */
  wheel?(dx: number): void;
  tap?(x: number, y: number): void;
  flick?(flick: Extract<Outcome, { kind: 'flick' }>): void;
  /** Whether a drag may turn the card all the way round. */
  readonly turnsFreely: boolean;
}
