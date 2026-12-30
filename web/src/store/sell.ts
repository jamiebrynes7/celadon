import type { FrontPack, Payment } from '../api.ts';
import type { Visits } from '../home/visits.ts';
import type { Session } from '../session.ts';
import type { Ui } from '../ui.ts';

/** Long enough for a screen reader to notice that a message went away. */
const BLINK = 100;

/**
 * Takes a pack in front, and shows how it went. tell shows the session's trouble,
 * or that there is none, and sold that the pack is the player's.
 */
export async function sellPack(session: Session, visits: Visits, ui: Ui, pack: FrontPack, payment: Payment, tell: () => void, sold: () => void) {
  if (!session.canPay(payment)) return;
  const taking = session.take(pack, payment);
  // Takes an old message away, so that the same one again is noticed.
  tell();
  const [isSold] = await Promise.all([taking, new Promise((done) => setTimeout(done, BLINK))]);
  if (isSold) {
    sold();
    ui.announce(`The ${pack.set.name} pack with ${pack.wrapper.name} is under Packs`);
  } else tell();
  await visits.refresh();
}
