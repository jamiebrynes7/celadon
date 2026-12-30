import './style.css';
import { fetchNotificationKey, removeSubscription, saveSubscription, testNotification } from './api.ts';
import { enter } from './entrance.ts';
import { onLeave, onLook } from './look.ts';
import { Notifications, thisDevice } from './notifications.ts';
import { ui } from './ui.ts';
import { Updates, buildOf } from './updates.ts';

const firstTab = enter(location, history);

const notifications = new Notifications(thisDevice(), { fetchKey: fetchNotificationKey, save: saveSubscription, remove: removeSubscription, test: testNotification });
// Before the game adds its own, so it comes first.
const showNotifications = ui.settings.addSwitch('Notifications', (isOn) => void notifications.turn(isOn));
const showTest = ui.settings.addButton('Test notification', 'Send', () => void notifications.test());
notifications.onChange = () => {
  const { isOn, isEnabled, words } = notifications.view;
  showNotifications(isOn, words, isEnabled);
  const test = notifications.testView;
  showTest(test.isShown, test.words, test.isEnabled);
};
notifications.onChange();
void notifications.look();
onLook(() => void notifications.look());
onLeave(() => notifications.leave());
// Whatever was in the way may be gone.
ui.settings.onOpen = () => { if (!notifications.view.isEnabled) void notifications.look(); };

/** Which game is on, and whether it could be loaded anew right now without the player losing anything. */
let game: { readonly isQuiet: boolean } | undefined;
let hasFailed = false;

/** Milliseconds after which the server counts as out of reach. */
const PATIENCE = 10_000;

async function ask() {
  const answer = await fetch('/', { cache: 'no-store', signal: AbortSignal.timeout(PATIENCE) });
  if (!answer.ok) throw new Error(`the page has status ${answer.status}`);
  return answer.text();
}

/** Rejects if the new page didn't come. Until then the player can't begin anything on this one. */
async function reload(): Promise<never> {
  document.body.inert = true;
  location.reload();
  await new Promise((done) => setTimeout(done, PATIENCE));
  // Otherwise it could still come, in the middle of something.
  stop();
  document.body.inert = false;
  throw new Error('the new page did not come');
}

const updates = new Updates({
  build: buildOf(document.documentElement.outerHTML),
  ask,
  reload,
  isVisible: () => document.visibilityState === 'visible',
  isQuiet: () => hasFailed || !notifications.isSaving && !!game?.isQuiet,
  notes: () => sessionStorage,
});
onLook(() => updates.look());

function hasWebGL() {
  try {
    return !!document.createElement('canvas').getContext('webgl2');
  } catch {
    return false;
  }
}

async function main() {
  if (hasWebGL()) {
    const { Game } = await import('./game.ts');
    let inDepth: InstanceType<typeof Game> | undefined;
    try {
      inDepth = new Game(ui);
    } catch (error) {
      console.warn('starting WebGL failed', error);
    }
    if (inDepth) {
      game = inDepth;
      return inDepth.start(firstTab);
    }
  }
  const { FlatGame } = await import('./flat.ts');
  const flat = new FlatGame(ui);
  game = flat;
  return flat.start(firstTab);
}

main().catch((error) => {
  console.error(error);
  hasFailed = true;
  ui.say('Something went wrong');
  // An app on the home screen has no button of its own for this, nor on the error page that it would get offline.
  ui.again.onclick = async () => {
    ui.again.disabled = true;
    ui.say('Trying again');
    try {
      await ask();
      await reload();
    } catch {
      ui.say('Can’t reach the server. Try again in a moment');
      ui.again.disabled = false;
    }
  };
  ui.again.hidden = false;
});
