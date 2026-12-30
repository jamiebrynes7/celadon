import type { HomeInfo } from './api.ts';
import { element } from './element.ts';
import { syncWords } from './home/sync.ts';
import { GEAR, svg } from './store/icons.ts';

const page = element<HTMLDialogElement>('settings'), gear = element<HTMLButtonElement>('gear'), switches = element('switches');
const todoist = element('todoist'), title = element('todoist-title'), checked = element('todoist-checked');

/** Setting the same text again could make screen readers repeat it. */
function write(place: HTMLElement, text: string) {
  if (place.textContent !== text) place.textContent = text;
}

/** Adds a row with a name, a line of explanation, and what the player can do. */
function addRow(tag: 'label' | 'div', name: string, control: HTMLElement) {
  const row = document.createElement(tag), words = document.createElement('span'), label = document.createElement('b'), why = document.createElement('small');
  const id = `setting-${switches.children.length}`;
  row.className = 'setting';
  label.id = `${id}-name`;
  label.textContent = name;
  why.id = `${id}-why`;
  words.append(label, why);
  row.append(words, control);
  switches.append(row);
  return { row, label, why };
}

/** The settings page, which covers the tab. The browser keeps the keyboard in it, closes it on Escape and then returns to the gear. */
export const settings = {
  /** The gear was pressed. */
  onGear: () => settings.open(),
  /** The page is on screen. */
  onOpen: () => {},
  /** The player is back on the tab. */
  onClose: () => {},

  get isOpen() {
    return page.open;
  },
  open() {
    page.showModal();
    // Its name is read out, and no button looks chosen.
    page.focus();
    page.scrollTop = 0;
    settings.onOpen();
  },

  /** Says how the Todoist sync is going, if the server has one. */
  show({ sync, now }: Pick<HomeInfo, 'sync' | 'now'>) {
    todoist.hidden = !sync;
    if (!sync) return;
    const words = syncWords(sync, now);
    todoist.classList.toggle('is-stale', sync.isStale);
    write(title, words.title);
    write(checked, words.checked);
  },

  /** Adds a switch with a line of explanation. The function that it returns shows how it is now, and whether it can be turned. */
  addSwitch(name: string, onTurn: (isOn: boolean) => void) {
    const input = document.createElement('input'), { label, why } = addRow('label', name, input);
    input.type = 'checkbox';
    input.setAttribute('role', 'switch');
    // The words are one label for a finger, but a name and an explanation for a screen reader.
    input.setAttribute('aria-labelledby', label.id);
    input.setAttribute('aria-describedby', why.id);
    input.onchange = () => onTurn(input.checked);
    return (isOn: boolean, explanation: string, isEnabled = true) => {
      input.checked = isOn;
      input.disabled = !isEnabled;
      write(why, explanation);
    };
  },

  /** Adds a button with a line of explanation. The function that it returns shows whether it is there, what the line says, and whether it can be pressed. */
  addButton(name: string, action: string, onPress: () => void) {
    const button = document.createElement('button'), { row, label, why } = addRow('div', name, button);
    button.type = 'button';
    button.textContent = action;
    button.setAttribute('aria-describedby', `${label.id} ${why.id}`);
    // The line changes on its own, after the press.
    why.setAttribute('role', 'status');
    button.onclick = () => { if (button.ariaDisabled !== 'true') onPress(); };
    return (isShown: boolean, explanation: string, isEnabled = true) => {
      row.hidden = !isShown;
      // Really disabled, it would lose the keyboard.
      button.ariaDisabled = `${!isEnabled}`;
      write(why, explanation);
    };
  },
};

gear.prepend(svg(GEAR));
gear.onclick = () => settings.onGear();
element('settings-close').onclick = () => page.close();
page.onclose = () => settings.onClose();
// The tab behind has keys of its own. Escape would close its binder too, also if it is held down for longer than the page is there.
addEventListener('keydown', (e) => { if (page.open || e.key === 'Escape' && e.repeat) e.stopPropagation(); }, true);
// The game keeps fingers from scrolling the page.
page.addEventListener('touchmove', (e) => { if (page.scrollHeight > page.clientHeight) e.stopPropagation(); }, { passive: true });
