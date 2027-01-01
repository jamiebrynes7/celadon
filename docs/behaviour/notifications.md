# Notifications

What the server tells the player's devices while they are away. The app's own reminder is in [app.md](app.md).

## What is told

r[notifications.ticket]
A new ticket is told when it comes. If several come at once, one message tells how many.

r[notifications.coins]
Coins that come from Todoist are told if the balance then buys more packs than before.

r[notifications.coins.duplicates]
Coins from duplicates aren't told by themselves, but count towards that balance.

r[notifications.saved-first]
Only what is saved is told.

r[notifications.leads-to-store]
A notification leads to the store.

## How it is sent

r[notifications.optional]
Without a public address in its settings, the server sends no notifications, and the game works the same otherwise.

r[notifications.every-device]
A message about tickets or coins goes to every device that is subscribed when it is first sent.

r[notifications.newest]
While a message waits at the server to be tried again, a newer one about the same, tickets or coins, takes its place.

r[notifications.retry]
A message that fails for now is tried again after 1, 5, 15 and 30 minutes, and only for the devices where it failed. Then it is dropped.

r[notifications.restart]
A message that waits at the server is lost if the server stops.

r[notifications.expiry]
The push service is asked to keep a message for 24 hours for a device it can't reach.

r[notifications.refused]
A message that the push service refuses for good is dropped at once, logged and counted, unless the device's subscription is gone.

r[notifications.gone]
A device whose subscription the push service says is gone is forgotten.

r[notifications.never-block]
Nothing but the answer to a test waits for the push service.

## Subscriptions

r[notifications.subscribe.repeat]
Subscribing again with the same endpoint keeps one subscription, with the newest keys. Removing one that isn't there changes nothing.

r[notifications.key]
The server keeps the key that signs its messages for as long as its database.

r[notifications.only-apple]
The server saves only endpoints that are https addresses under `push.apple.com`, and sends to no other address.

r[notifications.secret]
An endpoint, a browser's keys and the private signing key are never in a log, an error or the address of a request to Celadon.

r[notifications.contact]
The push service gets Celadon's public address as the contact, and never an email address.

## The test

r[notifications.test]
A test message goes only to the device that asked for it, 10 seconds later, also if the page was closed meanwhile.

r[notifications.test.saved-only]
A test goes only to a device that is subscribed, and only if none is underway for it.

r[notifications.test.once]
A test is never tried again.

r[notifications.test.outcome]
The answer to a test says whether the push service took it, and its reason if it refused.

r[notifications.test.in-time]
A test is answered within 30 seconds.
