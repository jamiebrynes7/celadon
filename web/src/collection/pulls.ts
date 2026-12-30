import type { OwnedCard } from '../api.ts';

const day = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });

/** Says how often a card was pulled, and when first. */
export function pulls({ count, firstOn }: Pick<OwnedCard, 'count' | 'firstOn'>) {
  const date = day.format(new Date(`${firstOn}T00:00:00Z`));
  return count === 1 ? `Pulled on ${date}` : `Pulled ${count} times, first on ${date}`;
}
