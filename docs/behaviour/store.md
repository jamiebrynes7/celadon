# The store

Where the player takes packs, with a ticket or with coins.

## What hangs there

r[store.lanes]
The store has one lane for each unlocked set and none for a locked one, in the order that the sets unlock.

r[store.front.is-sold]
The pack that a purchase takes has the set and the wrapper of the pack that was in front of that lane.

r[store.front.stays]
The pack in front of a lane stays the same until it is taken, also over a restart of the server.

r[store.front.next]
What comes after the pack in front isn't told: the app shows the packs behind it without their wrappers.

r[store.front.identity]
The server tells with each pack in front the number of the last purchase from its lane. It changes with every pack that comes to the front.

r[store.coming]
The app shows every locked set as still to come, and after them the later sets that it knows of and the server doesn't have.

r[store.coming.progress]
Of the sets still to come, the next one says how many of the cards that unlock it the player has seen. The others only say which set they come after.

## Purchases

r[store.purchase.price]
A pack costs one ticket, or the store's price in coins.

r[store.purchase.unaffordable]
A purchase that the player can't afford is refused. It takes no pack, no ticket and no coins.

r[store.purchase.atomic]
The payment, the pack and the next pack in front are saved together or not at all.

r[store.purchase.number]
Purchases are numbered from 1 without gaps, however they are paid. The server tells the number of the next one.

r[store.purchase.repeat]
Asking again for a purchase number that was used returns the pack it took, if the set is the same, and pays nothing. That goes before every other check of the request.

r[store.purchase.taken]
Asking for a number that was used for a pack of another set is refused as taken, and pays nothing.

r[store.purchase.taken-by-ticket]
A number whose pack became a ticket, in a game from before there were tickets, is refused as taken.

r[store.purchase.skipped]
A number past the next one is refused as invalid.

r[store.purchase.locked]
A new purchase from a set that is locked is refused, and so is any from a set that is unknown.

r[store.purchase.simultaneous]
Several requests with the same number at the same time take one pack and pay once.

r[store.price.past]
A new price leaves what was paid before as it was.

## Buying in the app

r[store.app.number]
The app buys with the number that came with the pack on screen, also if it knows of a newer one by then.

r[store.app.retry]
After a purchase that got no answer, trying again asks for the same number, until the app knows what became of it.

r[store.app.lost-answer]
If a purchase without an answer turns out to have worked, the app says so once the server has told it, unless the player has turned to something else by then.

r[store.app.taken-elsewhere]
If another device used the purchase number for a pack of another set, the app says that the store has changed, and nothing is paid.

r[store.app.same-pack]
If another device bought the same pack with that number, the player gets that pack and pays nothing more.

r[store.app.gone]
A pack that another device took leaves the store once the app hears of it.

r[store.app.unsaved-coins]
A purchase waits until the packs that were finished before it are saved or couldn't be.
