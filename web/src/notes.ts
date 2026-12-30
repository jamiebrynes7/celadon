/** What is kept on this device. */
export type Notes = Pick<Storage, 'getItem' | 'setItem'>;

/** The browser may refuse to keep anything, and then even reading this throws. */
export function browserNotes(): Notes {
  try {
    return localStorage;
  } catch {
    return { getItem: () => null, setItem: () => {} };
  }
}
