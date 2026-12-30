import type { HomeInfo, Payment } from '../api.ts';

export const canAfford = ({ tickets, coins, store }: Pick<HomeInfo, 'tickets' | 'coins' | 'store'>, payment: Payment) => (
  payment === 'ticket' ? tickets >= 1 : coins >= store.coinPrice
);

/** Turns the buttons that can't be paid off. Not disabled, because that would take the keyboard's place away. */
export function offer(buttons: Record<Payment, HTMLElement>, info: Pick<HomeInfo, 'tickets' | 'coins' | 'store'>) {
  buttons.ticket.ariaDisabled = String(!canAfford(info, 'ticket'));
  buttons.coins.ariaDisabled = String(!canAfford(info, 'coins'));
}
