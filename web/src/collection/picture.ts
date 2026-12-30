/** Milliseconds after which a picture counts as failed, because others wait for it. */
const PATIENCE = 10_000;

/** Loads a picture to paint with. Resolves to undefined if there is none, or it doesn't load. */
export async function loadPicture(url: string | undefined) {
  if (!url) return undefined;
  const picture = new Image();
  picture.src = url;
  try {
    await Promise.race([picture.decode(), new Promise((_, fail) => setTimeout(() => fail(new Error('it took too long')), PATIENCE))]);
    return picture;
  } catch (error) {
    console.warn(`loading ${url} failed`, error);
    return undefined;
  }
}
