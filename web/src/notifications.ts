import { RefusedError, type SubscriptionInfo, type TestOutcome } from './api.ts';

/** The part of the browser's PushSubscription that is needed. */
export type Subscription = Pick<PushSubscription, 'endpoint' | 'unsubscribe'> & {
  options: Pick<PushSubscriptionOptions, 'applicationServerKey'>;
  toJSON(): PushSubscriptionJSON;
};

export type Device = {
  /** Missing if the browser can't show notifications without a service worker. */
  push?: {
    getSubscription(): Promise<Subscription | null>;
    subscribe(options: { userVisibleOnly: true; applicationServerKey: Uint8Array<ArrayBuffer> }): Promise<Subscription>;
  };
  permission(): NotificationPermission;
  isPhone: boolean;
  /** An iPhone only lets apps on the home screen show any. */
  isInstalled: boolean;
};

export type Server = {
  /** Resolves to undefined if the server sends no notifications. */
  fetchKey(): Promise<string | undefined>;
  save(subscription: SubscriptionInfo): Promise<void>;
  remove(endpoint: string): Promise<void>;
  test(endpoint: string): Promise<TestOutcome>;
};

/** How the switch looks, and the line under it. */
export type View = { isOn: boolean; isEnabled: boolean; words: string };

/** How the button for a test looks, and the line next to it. */
export type TestView = { isShown: boolean; isEnabled: boolean; words: string };

/** A test message. hasLeft is whether the page was out of sight since, which may cut its connection. */
type Test = { isUnderway: boolean; hasLeft: boolean; words: string };

/** Whether this device is told about tickets and coins, which is the case while it has a subscription. */
export class Notifications {
  private device: Device;
  private server: Server;
  /** What the server signs with. Null if it sends no notifications, and undefined as long as it hasn't answered. */
  private key?: string | null;
  private isOutOfReach = false;
  private subscription: Subscription | null = null;
  /** What the player wants, until it has worked or failed. */
  private wanted?: boolean;
  private trouble = '';
  /** One thing after the other, so that the server ends up with the latest. */
  private work: Promise<void> = Promise.resolve();
  private jobs = 0;
  /** The last one, as long as the switch stays on. */
  private lastTest?: Test;
  onChange = () => {};

  constructor(device: Device, server: Server) {
    this.device = device;
    this.server = server;
  }

  /** Whether something is still on its way to the server. */
  get isSaving() {
    return this.jobs > 0;
  }

  get view(): View {
    const { key } = this, blocked = this.whyNot;
    if (blocked) return { isOn: false, isEnabled: false, words: blocked };
    return {
      isOn: this.wanted ?? !!this.subscription,
      isEnabled: !!key,
      words: key === undefined ? this.isOutOfReach ? 'Can’t reach the server' : 'Checking with the server' : this.trouble || 'When a ticket comes or your coins buy another pack',
    };
  }

  get testView(): TestView {
    return {
      // Not while the switch is on its way, as only a saved subscription can be tested.
      isShown: this.view.isOn && !!this.subscription && this.wanted === undefined,
      isEnabled: !this.lastTest?.isUnderway,
      words: this.lastTest?.words || 'See if they reach this device',
    };
  }

  /** What to subscribe with, if this page can. */
  private get push() {
    const { push, isPhone, isInstalled } = this.device;
    return isPhone && !isInstalled ? undefined : push;
  }

  /** Why the device can't have any, whatever the player does here. */
  private get whyNot() {
    const { device: { permission, isPhone, isInstalled }, key } = this;
    if (!this.push) return isPhone && !isInstalled ? 'Add Celadon to your home screen to get them' : 'This browser can’t show them';
    if (permission() === 'denied') return `Your ${isPhone ? 'phone' : 'browser'} said no. Allow them in ${isPhone ? 'iOS Settings' : 'its settings'}`;
    if (key === null) return 'They aren’t available at the moment';
    return '';
  }

  /** The page started, or is looked at again. The server gets a subscription that the device has, as it may have lost it. */
  look() {
    return this.queue(async (push) => {
      try {
        // Every time, as the page may stay open for longer than the server keeps its key.
        this.key = await this.server.fetchKey() ?? null;
      } catch (error) {
        this.key ||= undefined;
        this.isOutOfReach = true;
        console.warn('asking for the key for notifications failed', error);
      }
      try {
        this.subscription = await push.getSubscription();
        if (!this.subscription || !this.key) return;
        if (!isFor(this.subscription, this.key)) this.subscription = await this.renew(this.subscription);
        if (!this.subscription) return;
        await this.server.save(infoOf(this.subscription));
        this.trouble = '';
      } catch (error) {
        console.warn('checking the notifications failed', error);
      }
    });
  }

  /** The server has lost its old key. iOS may want a tap for a new subscription, and then there is none. */
  private async renew(old: Subscription) {
    await old.unsubscribe();
    return this.subscribe().catch((error) => {
      console.warn('renewing the subscription failed', error);
      this.trouble = 'They went off by themselves. Turn them on again';
      return null;
    });
  }

  /**
   * The player turns the switch, which stays as it is while the last turn is still on its way. It must be called right
   * in the handler of a tap, or iOS doesn't ask for permission.
   */
  turn(isOn: boolean) {
    if (this.wanted !== undefined) {
      this.onChange();
      return this.work;
    }
    const asked = isOn ? this.subscribe() : undefined;
    // The queue may take longer to get to it, and then the browser would report it.
    asked?.catch(() => {});
    this.wanted = isOn;
    this.trouble = '';
    this.lastTest = undefined;
    this.onChange();
    return this.queue(async () => {
      this.trouble = await (asked ? this.start(asked) : this.stop());
      this.wanted = undefined;
    });
  }

  private async subscribe() {
    const { push, key } = this;
    if (!push || !key) throw new Error('there is nothing to subscribe with');
    return push.subscribe({ userVisibleOnly: true, applicationServerKey: bytesOf(key) });
  }

  /** Resolves to what went wrong. */
  private async start(asked: Promise<Subscription>) {
    try {
      this.subscription = await asked;
    } catch (error) {
      console.warn('subscribing failed', error);
      // The player closed the question, or said no.
      return this.device.permission() === 'granted' ? 'That didn’t work. Try it again' : '';
    }
    try {
      await this.server.save(infoOf(this.subscription));
      return '';
    } catch (error) {
      console.warn('saving the subscription failed', error);
      await this.subscription.unsubscribe().catch((error) => console.warn('unsubscribing failed', error));
      this.subscription = null;
      return 'The server couldn’t save that. Try it again';
    }
  }

  private async stop() {
    const { subscription } = this;
    if (!subscription) return '';
    try {
      await this.server.remove(subscription.endpoint);
    } catch (error) {
      console.warn('removing the subscription failed', error);
      return 'The server couldn’t save that. Try it again';
    }
    try {
      if (!(await subscription.unsubscribe())) throw new Error('the browser kept the subscription');
      this.subscription = null;
      return '';
    } catch (error) {
      console.warn('unsubscribing failed', error);
      await this.server.save(infoOf(subscription)).catch((error) => console.warn('saving the subscription failed', error));
      return 'That didn’t work. Try it again';
    }
  }

  /** The page is out of sight. */
  leave() {
    if (this.lastTest) this.lastTest.hasLeft = true;
  }

  /** The player wants a test message. Nothing waits for it, as it takes a while. */
  async test() {
    const { subscription, testView: { isShown, isEnabled } } = this;
    if (!subscription || !isShown || !isEnabled) return;
    const test: Test = { isUnderway: true, hasLeft: false, words: 'Close Celadon now. It comes in 10 seconds' };
    this.lastTest = test;
    this.onChange();
    try {
      const { isTaken, reason } = await this.server.test(subscription.endpoint);
      if (isTaken) test.words = 'The push service took it. The rest is up to your device';
      else test.words = `The push service didn’t take it${reason ? `: ${reason}` : ''}`;
    } catch (error) {
      console.warn('testing the notifications failed', error);
      test.words = whyNoTest(error, test.hasLeft);
    }
    test.isUnderway = false;
    this.onChange();
  }

  private queue(job: (push: NonNullable<Device['push']>) => Promise<void>) {
    const { push } = this;
    if (!push) {
      this.onChange();
      return Promise.resolve();
    }
    this.jobs++;
    this.work = this.work.then(() => job(push)).finally(() => {
      this.jobs--;
      this.onChange();
    });
    return this.work;
  }
}

function whyNoTest(error: unknown, hasLeft: boolean) {
  // Closing Celadon cuts the connection, and the server sends the test all the same.
  if (!(error instanceof RefusedError)) return hasLeft ? '' : 'Can’t reach the server';
  if (error.code === 'test_underway') return 'One is already on its way';
  if (error.code === 'not_subscribed') return 'The server doesn’t know this device. Turn them off and on again';
  if (error.code === 'no_answer') return 'The push service didn’t answer. Try it again';
  return 'That didn’t work. Try it again';
}

const infoOf = (subscription: Subscription) => {
  const { endpoint, keys: { p256dh = '', auth = '' } = {} } = subscription.toJSON();
  return { endpoint: endpoint ?? subscription.endpoint, keys: { p256dh, auth } };
};

/** Whether the subscription was made with the key. A browser that doesn't say is believed. */
function isFor({ options: { applicationServerKey: made } }: Subscription, key: string) {
  if (!made) return true;
  const wanted = bytesOf(key), has = new Uint8Array(made);
  return has.length === wanted.length && has.every((byte, i) => byte === wanted[i]);
}

const bytesOf = (base64url: string) => Uint8Array.from(atob(base64url.replaceAll('-', '+').replaceAll('_', '/')), (c) => c.charCodeAt(0));

/** What this browser can do. */
export function thisDevice(): Device {
  const { userAgent, maxTouchPoints } = navigator;
  return {
    push: (window as { pushManager?: PushManager }).pushManager,
    permission: () => globalThis.Notification?.permission ?? 'default',
    // An iPad says that it is a Mac.
    isPhone: /iPhone|iPad|iPod/.test(userAgent) || userAgent.includes('Macintosh') && maxTouchPoints > 1,
    isInstalled: matchMedia('(display-mode: standalone)').matches,
  };
}
