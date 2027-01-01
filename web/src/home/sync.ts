import type { Sync } from '../api.ts';

/** How the sync is going, for the settings page and nowhere else: see docs/decisions/2026-12-30-sync-trouble-only-in-settings.md. now is the server's time. */
export const syncWords = (sync: Sync, now: number) => ({
  title: sync.isStale ? 'Todoist sync isn’t working' : 'Todoist sync',
  checked: lastChecked(sync, now),
});

/** When Todoist was last checked, in words that go under its name. now is the server's time. */
export function lastChecked({ syncedAt }: Pick<Sync, 'syncedAt'>, now: number) {
  if (syncedAt === undefined) return 'Not checked yet';
  const at = new Date(syncedAt), time = at.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
  if (at.toDateString() === new Date(now).toDateString()) return `Last checked at ${time}`;
  return `Last checked on ${at.toLocaleDateString('en-GB', { day: 'numeric', month: 'long' })} at ${time}`;
}
