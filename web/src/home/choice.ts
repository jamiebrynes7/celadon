/** What the player wants to open: a waiting pack or a half-open one. */
export type Choice = { kind: 'waiting' | 'half-open'; id: number };
