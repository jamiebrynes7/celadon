# Notifications

What the server tells the player's devices while they are away: browsers with a subscription, and iPhones with the app. Apple's push service takes the messages for both. The app's switch and its own reminder are in [app.md](app.md).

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
The server sends to browsers only with a public address in its settings, and to the app only with the settings for Apple's push service. Each works without the other, and the game works the same without both.

r[notifications.every-device]
A message about tickets or coins goes to every device that is saved when it is first sent, a browser or a phone with the app.

r[notifications.newest]
While a message waits at the server to be tried again, a newer one about the same, tickets or coins, takes its place.

r[notifications.app.newest]
On a phone with the app, a newer message about tickets takes the place of an older one, and so does one about coins. A test takes the place of none.

r[notifications.retry]
A message that fails for now is tried again after 1, 5, 15 and 30 minutes, and only for the devices where it failed. Then it is dropped.

r[notifications.restart]
A message that waits at the server is lost if the server stops.

r[notifications.expiry]
The push service is asked to keep a message for 24 hours for a device it can't reach.

r[notifications.refused]
A message that the push service refuses for good is dropped at once, logged and counted, unless the device is gone.

r[notifications.gone]
A browser is forgotten once the push service answers that its subscription is gone, with 404 or 410, and a phone with the app once it answers with 410.

r[notifications.app.kept]
A phone with the app stays saved after any other refusal, also if Apple calls its token or the server's key wrong.

r[notifications.app.environment]
A message for the app goes to the one of Apple's two push services, for development or for release, that belongs to the build on that phone.

r[notifications.app.key-age]
The server signs in at Apple's push service for the app with the same token for at least 20 minutes, unless its clock was set back by more than a minute, and never with one that is an hour old.

r[notifications.never-block]
Nothing but the answer to a test waits for the push service.

## Subscriptions and phones

r[notifications.subscribe.repeat]
Subscribing again with the same endpoint keeps one subscription, with the newest keys. Removing one that isn't there changes nothing.

r[notifications.app.repeat]
Saving a phone again keeps one, with the newest environment. Removing one that isn't there changes nothing.

r[notifications.app.valid]
The server saves a phone only if its token is at most 256 bytes in hex and its environment is `sandbox` or `production`.

r[notifications.key]
The server keeps the key that signs its messages to browsers for as long as its database.

r[notifications.only-apple]
The server saves only endpoints that are https addresses under `push.apple.com`, and sends to no address outside of it, for browsers and for the app.

r[notifications.secret]
An endpoint, a browser's keys, a phone's token, the private signing key, and the key for Apple's push service with what it signed are never in a log, an error or the address of a request to Celadon.

r[notifications.contact]
With a message to a browser, the push service gets Celadon's public address as the contact, and never an email address. With one to the app it gets neither.

## The test

r[notifications.test]
A test message goes only to the device that asked for it, 10 seconds later, also if the page or the app was closed meanwhile.

r[notifications.test.saved-only]
A test goes only to a device that is saved, and only if none is underway for it.

r[notifications.test.once]
A test is never tried again.

r[notifications.test.outcome]
The answer to a test says whether the push service took it, and its reason if it refused.

r[notifications.test.in-time]
A test is answered within 30 seconds.
