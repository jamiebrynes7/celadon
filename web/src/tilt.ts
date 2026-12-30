import type { Motion } from './motion.ts';
import type { Notes } from './notes.ts';

type Options = {
  motion: Pick<Motion, 'isAvailable' | 'needsTap' | 'start' | 'stop' | 'ask'>;
  isTouch: boolean;
  /** Using them may throw, and then the switch works until the page closes. */
  notes: Notes;
};

const KEY = 'tilt';

/** Whether things tilt along with the phone: the player's switch, and what iOS says about it. */
export class Tilt {
  private motion: Options['motion'];
  private notes: Notes;
  /** Whether the player can switch it. */
  readonly hasSwitch: boolean;
  private isSwitchedOn: boolean;
  /** iPhones forget it once the browser or the app is closed. Other devices need none. */
  private answer?: 'granted' | 'denied';
  private isAsking = false;
  /** The answer came. */
  onAnswer = () => {};

  constructor({ motion, isTouch, notes }: Options) {
    this.motion = motion;
    this.notes = notes;
    this.hasSwitch = isTouch && motion.isAvailable;
    this.isSwitchedOn = this.recall();
    if (!motion.needsTap) this.answer = 'granted';
    this.follow();
  }

  get isOn() {
    return this.isSwitchedOn;
  }

  /** The switch is on, but iOS keeps the motion to itself until the next launch. */
  get isDeclined() {
    return this.isOn && this.answer === 'denied';
  }

  /** Lets iOS ask the player, unless that isn't needed. It must be called right in the handler of a tap, or iOS refuses. Then the next call tries again. */
  ask() {
    if (!this.isOn || !this.hasSwitch || this.answer || this.isAsking) return;
    this.isAsking = true;
    void this.motion.ask().then((answer) => {
      this.isAsking = false;
      this.answer = answer;
      this.follow();
      this.onAnswer();
    });
  }

  /** The player turns the switch. On may let iOS ask right away, as that is a tap. */
  turn(isOn: boolean) {
    this.isSwitchedOn = isOn;
    try {
      this.notes.setItem(KEY, isOn ? 'on' : 'off');
    } catch (error) {
      console.warn('remembering the tilt switch failed', error);
    }
    this.follow();
    this.ask();
  }

  private follow() {
    if (this.isOn && this.answer === 'granted') this.motion.start();
    else this.motion.stop();
  }

  private recall() {
    try {
      return this.notes.getItem(KEY) !== 'off';
    } catch {
      return true;
    }
  }
}
