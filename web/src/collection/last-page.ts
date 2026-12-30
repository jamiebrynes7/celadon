const key = (set: string) => `celadon page ${set}`;

/** The page of a set's binder that was last looked at on this device, or the first. */
export function lastPage(set: string) {
  try {
    const page = Number(localStorage.getItem(key(set)));
    return Number.isInteger(page) && page > 0 ? page : 0;
  } catch {
    // Storage may be blocked. Then every visit starts at the first page.
    return 0;
  }
}

export function rememberPage(set: string, page: number) {
  try {
    localStorage.setItem(key(set), String(page));
  } catch (error) {
    console.warn('remembering the page failed', error);
  }
}
