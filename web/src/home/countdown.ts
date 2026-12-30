const MINUTE = 60_000, HOUR = 60 * MINUTE;

/** The time until the next ticket, in words. */
export function countdown(ms: number) {
  if (ms <= 0) return 'The next ticket is on its way';
  if (ms < MINUTE) return `Next ticket in ${Math.ceil(ms / 1000)} s`;
  const hours = Math.floor(ms / HOUR), minutes = Math.floor((ms % HOUR) / MINUTE);
  return `Next ticket in ${[hours && `${hours} h`, minutes && `${minutes} min`].filter(Boolean).join(' ')}`;
}
