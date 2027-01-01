import type { Tab } from './ui.ts';

/**
 * The tab to start on, by the page's address. A notification leads to the store with ?tab=store, which
 * internal/notify/browsers.go writes. It is removed from the address, so that a later reload starts on Packs.
 */
export function enter(location: Pick<Location, 'href'>, history: Pick<History, 'state' | 'replaceState'>): Tab {
  const url = new URL(location.href), tab = url.searchParams.get('tab');
  if (tab === null) return 'packs';
  url.searchParams.delete('tab');
  history.replaceState(history.state, '', url);
  return tab === 'store' ? 'store' : 'packs';
}
