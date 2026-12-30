/** Whether the player asked their device for less motion. */
export const isCalm = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
