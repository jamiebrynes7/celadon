# Openings

Opening a pack, its cards one by one, and the summary.

## What is in a pack

r[openings.contents]
A pack has 11 different cards of its set, in this order: 7 commons, 3 uncommons, and a rare or a holo. In Base Set, 5 commons and 2 basic Energies take the place of the 7 commons.

r[openings.holo.chance]
The last card is a holo in one pack of three, apart from the guarantee.

r[openings.holo.guarantee]
After 9 opened packs in a row without a holo, the next pack that is opened has one. Packs of every set count together, and so do half-open ones.

r[openings.holo.secret]
Nothing tells that a holo is due: not the API, the app, a metric or the log.

r[openings.odds]
Within a rarity, every card of the set is equally likely, and so is every wrapper of a set.

r[openings.drawn-when-opened]
The cards are drawn when the pack is opened. Nothing says anything about them before, and neither does the wrapper.

## Opening and carrying on

r[openings.repeat]
Opening a pack that is open already returns the same cards.

r[openings.atomic]
A pack is opened only if all of its cards are saved.

r[openings.seen]
The server remembers how many cards of a pack were turned over. That number never goes down.

r[openings.resume]
A half-open pack goes on at its first card that wasn't turned over, on any device. If all of them were, it goes on at the summary.

r[openings.finish]
A pack is finished when its summary is reached. From then on all of its cards count for the collection and for unlocking, also those that were skipped.

r[openings.finish.repeat]
Finishing a pack again changes nothing.

r[openings.leave]
The player can leave an opening before the summary, and the pack is then half-open.

r[openings.waiting-for-pictures]
Skipping to the summary finishes the pack only once the pictures are loaded or couldn't be had. Whoever leaves before can carry on.

## Nothing gives a card away

r[openings.secret.pack]
Until the first card is turned over, every pack of the same wrapper looks and feels the same in the app, from the table on. Only how long its pictures take to load may differ.

r[openings.secret.face-down]
Until a card starts to turn over, nothing in the app hints at it: not its name, colour, rarity, movement or haptics, nor what VoiceOver reads. The one exception is a duplicate of it in another pack: see `coins.duplicate` in [coins.md](coins.md).

r[openings.secret.mark]
Whether a card is new or a duplicate shows only once its back is out of view.

r[openings.secret.last-card]
Whether the last card is new or a duplicate shows only once its spin is over.

r[openings.secret.skipped]
After skipping, nothing tells of a card before it shows its face. What the pack brought in all shows only once every card does.

## When the server doesn't answer

r[openings.app.no-answer]
An opening starts only once the server has answered, and until then the ball keeps the pack. If the pack can't be opened, the ball lets it out again, and the app says so.

r[openings.app.shown-pack]
The pack that the player gives to the ball is the one that opens.

r[openings.app.retry]
Trying again after a failure opens the same pack.

r[openings.app.unsaved]
A card that couldn't be saved as turned over holds nothing up, and the next save covers it. If there is none, the card is face down again when the player carries on.

r[openings.app.unsaved-finish]
If the server couldn't save that a pack was finished, the pack is half-open again. Carrying on with it finishes it, and its coins are paid once.

r[openings.app.finished-elsewhere]
If the pack was finished on another device, the app says so instead of opening it.
