import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { RefusedError, type TestOutcome } from './api.ts';
import { Notifications, type Device, type Server, type Subscription } from './notifications.ts';

const KEY = 'BKey', OTHER = 'BOld', OFFER = 'When a ticket comes or your coins buy another pack';
const bytes = (key: string) => Uint8Array.from(atob(key), (c) => c.charCodeAt(0));

/** What the phone has, what the server has, and what goes wrong. */
let onPhone: Subscription | null, onServer: Set<string>, log: string[], permission: NotificationPermission, answer: NotificationPermission;
let serverKey: string | undefined, isServerDown: boolean, needsTap: boolean, keepsIt: boolean, made: number;
/** The tests that wait for the server's answer. */
let tests: { endpoint: string; answer(outcome: TestOutcome): void; fail(error: Error): void }[];

beforeEach((t) => {
  onPhone = null;
  onServer = new Set();
  log = [];
  permission = 'default';
  answer = 'granted';
  serverKey = KEY;
  isServerDown = needsTap = keepsIt = false;
  made = 0;
  tests = [];
  if ('mock' in t) t.mock.method(console, 'warn', () => {});
});

function subscription(key: string): Subscription {
  const endpoint = `https://web.push.apple.com/${++made}`;
  return {
    endpoint,
    options: { applicationServerKey: bytes(key).buffer },
    toJSON: () => ({ endpoint, expirationTime: null, keys: { p256dh: 'p', auth: 'a' } }),
    unsubscribe: async () => {
      if (keepsIt) return false;
      onPhone = null;
      return true;
    },
  };
}

const push: NonNullable<Device['push']> = {
  getSubscription: async () => onPhone,
  subscribe: async ({ applicationServerKey }) => {
    log.push('asked');
    if (needsTap) throw new Error('NotAllowedError');
    permission = answer;
    if (permission !== 'granted') throw new Error('NotAllowedError');
    return onPhone = subscription(btoa(String.fromCharCode(...applicationServerKey)));
  },
};

const reach = () => { if (isServerDown) throw new Error('offline'); };
const server: Server = {
  fetchKey: async () => {
    reach();
    return serverKey;
  },
  save: async ({ endpoint, keys }) => {
    reach();
    assert.deepEqual(keys, { p256dh: 'p', auth: 'a' });
    onServer.add(endpoint);
  },
  remove: async (endpoint) => {
    reach();
    onServer.delete(endpoint);
  },
  test: (endpoint) => new Promise((answer, fail) => { tests.push({ endpoint, answer, fail }); }),
};

async function launch(device: Partial<Device> = {}) {
  const notifications = new Notifications({ push, permission: () => permission, isPhone: true, isInstalled: true, ...device }, server);
  await notifications.look();
  return notifications;
}
const off = { isOn: false, isEnabled: true, words: OFFER }, on = { ...off, isOn: true };

test('it is off at first, and nothing asks', async () => {
  assert.deepEqual((await launch()).view, off);
  assert.deepEqual(log, []);
});

test('turning it on asks in the tap itself, and the server gets the subscription', async () => {
  const n = await launch(), done = n.turn(true);
  assert.deepEqual(log, ['asked'], 'later, the tap would be over');
  assert.deepEqual([n.view.isOn, n.isSaving], [true, true]);
  await done;
  assert.deepEqual([n.view, n.isSaving], [on, false]);
  assert.deepEqual([...onServer], [onPhone?.endpoint]);
  assert.deepEqual((await launch()).view, on, 'also after a restart');
});

test('turning it off removes the subscription from the phone and the server', async () => {
  const n = await launch();
  await n.turn(true);
  await n.turn(false);
  assert.deepEqual([n.view, onPhone, onServer.size], [off, null, 0]);
});

test('it takes one turn at a time', async () => {
  const n = await launch();
  let shown: boolean | undefined;
  n.onChange = () => { shown = n.view.isOn; };
  void n.turn(true);
  shown = undefined;
  await n.turn(false);
  assert.deepEqual([n.view, shown, onServer.has(onPhone!.endpoint)], [on, true, true]);
});

test('after a no, the switch is off and says where to allow it', async () => {
  const n = await launch();
  answer = 'denied';
  await n.turn(true);
  const no = { isOn: false, isEnabled: false, words: 'Your phone said no. Allow them in iOS Settings' };
  assert.deepEqual([n.view, onServer.size], [no, 0]);
  assert.deepEqual((await launch({ isPhone: false })).view, { ...no, words: 'Your browser said no. Allow them in its settings' });
  // The player allowed it there, and comes back.
  permission = answer = 'granted';
  await n.look();
  assert.deepEqual(n.view, off);
});

test('if the question is closed without an answer, it is just off', async () => {
  const n = await launch();
  answer = 'default';
  await n.turn(true);
  assert.deepEqual(n.view, off);
});

test('if the server can’t save it, the switch goes back and says so', async () => {
  const n = await launch(), words = 'The server couldn’t save that. Try it again';
  isServerDown = true;
  await n.turn(true);
  assert.deepEqual([n.view, onPhone], [{ ...off, words }, null]);
  isServerDown = false;
  await n.turn(true);
  assert.deepEqual(n.view, on);
  isServerDown = true;
  await n.turn(false);
  assert.deepEqual([n.view, onPhone === null], [{ ...on, words }, false]);
});

test('if the phone keeps the subscription, so does the server', async () => {
  const n = await launch();
  await n.turn(true);
  keepsIt = true;
  await n.turn(false);
  assert.deepEqual([n.view.isOn, onServer.size], [true, 1]);
});

test('every start sends the subscription again', async () => {
  await (await launch()).turn(true);
  onServer.clear();
  await launch();
  assert.deepEqual([...onServer], [onPhone?.endpoint]);
});

test('a subscription for another key is made anew, or is off if that takes a tap', async () => {
  permission = 'granted';
  onPhone = subscription(OTHER);
  assert.deepEqual((await launch()).view, on);
  assert.deepEqual([...onServer], ['https://web.push.apple.com/2']);
  onPhone = subscription(OTHER);
  needsTap = true;
  onServer.clear();
  assert.deepEqual([(await launch()).view, onServer.size], [{ ...off, words: 'They went off by themselves. Turn them on again' }, 0]);
});

test('where it isn’t possible, the switch says why', async () => {
  const why = async (device: Partial<Device>) => {
    const { isEnabled, isOn, words } = (await launch(device)).view;
    assert.deepEqual([isEnabled, isOn], [false, false]);
    return words;
  };
  assert.equal(await why({ push: undefined, isPhone: false, isInstalled: false }), 'This browser can’t show them');
  assert.equal(await why({ push: undefined }), 'This browser can’t show them');
  assert.equal(await why({ push: undefined, isInstalled: false }), 'Add Celadon to your home screen to get them');
  serverKey = undefined;
  assert.equal(await why({}), 'They aren’t available at the moment');
});

test('a page that stays open notices that the server has another key', async () => {
  const n = await launch();
  await n.turn(true);
  serverKey = 'BNew';
  await n.look();
  assert.deepEqual([n.view, onServer.has('https://web.push.apple.com/2')], [on, true]);
});

test('an old failure is forgotten once the server has the subscription again', async () => {
  const n = await launch();
  await n.turn(true);
  isServerDown = true;
  await n.turn(false);
  await n.look();
  assert.notEqual(n.view.words, OFFER);
  isServerDown = false;
  await n.look();
  assert.deepEqual(n.view, on);
});

test('until the server has answered, the switch says so', async () => {
  const n = new Notifications({ push, permission: () => permission, isPhone: true, isInstalled: true }, server);
  assert.deepEqual(n.view, { isOn: false, isEnabled: false, words: 'Checking with the server' });
  await n.look();
  assert.deepEqual(n.view, off);
});

test('a server out of reach is asked again', async () => {
  await (await launch()).turn(true);
  isServerDown = true;
  const n = await launch();
  assert.deepEqual(n.view, { isOn: true, isEnabled: false, words: 'Can’t reach the server' });
  isServerDown = false;
  await n.look();
  assert.deepEqual(n.view, on);
});

const testOffer = { isShown: true, isEnabled: true, words: 'See if they reach this device' };
const underway = { isShown: true, isEnabled: false, words: 'Close Celadon now. It comes in 10 seconds' };

async function launchOn() {
  const n = await launch();
  await n.turn(true);
  return n;
}

test('a test is only offered while the switch is on', async () => {
  const n = await launch(), isShown = () => n.testView.isShown;
  assert.equal(isShown(), false);
  const turning = n.turn(true);
  assert.equal(isShown(), false, 'not before the server has the subscription');
  await n.test();
  assert.equal(tests.length, 0);
  await turning;
  assert.deepEqual(n.testView, testOffer);
  const back = n.turn(false);
  assert.equal(isShown(), false);
  await back;
  assert.equal(isShown(), false);
  onPhone = subscription(KEY);
  permission = 'denied';
  assert.equal((await launch()).testView.isShown, false);
});

test('a test is for this device, one at a time, and says how it went', async () => {
  const n = await launchOn();
  let shown = n.testView;
  n.onChange = () => { shown = n.testView; };
  const words = async (outcome: TestOutcome) => {
    const done = n.test();
    assert.deepEqual(shown, underway, 'right after the tap');
    void n.test();
    assert.deepEqual(tests.map(({ endpoint }) => endpoint), [onPhone?.endpoint]);
    tests.pop()?.answer(outcome);
    await done;
    assert.equal(shown.isEnabled, true);
    return shown.words;
  };
  assert.equal(await words({ isTaken: true }), 'The push service took it. The rest is up to your device');
  assert.equal(await words({ isTaken: false, reason: 'BadWebPushTopic' }), 'The push service didn’t take it: BadWebPushTopic');
  assert.equal(await words({ isTaken: false }), 'The push service didn’t take it');
});

test('a test that the server can’t do says why', async () => {
  const n = await launchOn();
  for (const [error, words] of [
    [new RefusedError('', 'test_underway'), 'One is already on its way'],
    [new RefusedError('', 'not_subscribed'), 'The server doesn’t know this device. Turn them off and on again'],
    [new RefusedError('', 'no_answer'), 'The push service didn’t answer. Try it again'],
    [new RefusedError(''), 'That didn’t work. Try it again'],
    [new TypeError('Load failed'), 'Can’t reach the server'],
  ] as const) {
    const done = n.test();
    tests.pop()?.fail(error);
    await done;
    assert.deepEqual(n.testView, { ...testOffer, words });
  }
});

test('a connection cut by closing Celadon is no failure, and an outcome that still comes is shown', async () => {
  const n = await launchOn();
  let done = n.test();
  n.leave();
  tests.pop()?.fail(new TypeError('Load failed'));
  await done;
  assert.deepEqual(n.testView, testOffer);
  done = n.test();
  n.leave();
  tests.pop()?.answer({ isTaken: false, reason: 'BadWebPushTopic' });
  await done;
  assert.equal(n.testView.words, 'The push service didn’t take it: BadWebPushTopic');
});

test('turning the switch forgets the test', async () => {
  const n = await launchOn(), done = n.test();
  await n.turn(false);
  await n.turn(true);
  assert.deepEqual(n.testView, testOffer);
  tests.pop()?.fail(new RefusedError('', 'not_subscribed'));
  await done;
  assert.deepEqual(n.testView, testOffer);
});
