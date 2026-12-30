/** Calls back whenever the page goes out of sight. */
export function onLeave(leave: () => void) {
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') leave(); });
}

/** Calls back whenever the page is looked at again after it was away, or the network is back. Loading it doesn't count. */
export function onLook(look: () => void) {
  const check = () => { if (document.visibilityState === 'visible') look(); };
  document.addEventListener('visibilitychange', check);
  addEventListener('pageshow', (e) => { if (e.persisted) check(); });
  addEventListener('online', check);
}
