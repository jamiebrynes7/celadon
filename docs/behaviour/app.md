# The iPhone app

What belongs to the phone and the app as a whole. What the app does with packs, in the store, in an opening and in the collection is in the files about those.

## The server

r[app.server.ask]
At its first start, the app asks for the address of the server. It keeps one only if Celadon answers there.

r[app.server.https]
The app uses a server without https only if its address is the phone itself or on the local network: a private or link-local IP address, a name without a dot, or one that ends in `.local`.

r[app.server.change]
With another address, the app forgets all that it kept of the server before: its pictures, which sets have arrived and the pages that binders were left at. The settings of the phone stay.

r[app.server.decides]
Prices, the cards of a pack, what a duplicate earns and which sets are unlocked come only from the server's answers.

r[app.server.no-answer]
If the server can't be reached and the app has nothing to show yet, it says so.

r[app.server.again]
While the server can't be reached, the app asks again by itself, also if it still shows what it knew.

r[app.server.news]
While a tab is on screen, the app asks the server for news every minute, when the next ticket comes, and when the player returns to the app.

r[app.server.save-on-leave]
What the player did last is still sent if they leave the app right after it, for as long as iOS lets the app run on.

r[app.server.late-answer]
An answer that was asked for before something the player did never undoes it on screen: a pack that was opened or bought doesn't come back or vanish.

r[app.server.only]
The app never asks for a picture at an address in an answer that isn't on the player's server.

r[app.pictures.stand-in]
A picture that can't be had has a stand-in, and the game goes on.

r[app.pictures.valid]
The app keeps only complete pictures, and not, for example, a proxy's sign-in page.

r[app.update]
An update of the app keeps the server's address, which sets have arrived, the pages of the binders and the settings.

## Playing

r[app.still-behind-settings]
The game stands still behind the settings. What the player held goes back to its place, and news shows only once they return.

r[app.voiceover]
Every pack, card, peg, binder and page that can be tapped has a button for VoiceOver.

r[app.reduced-motion]
With reduced motion, the screen neither flashes nor shakes, and no sparks fly.

## Tilt

r[app.tilt.switch]
The player can switch off that the game follows the phone. The app remembers that, and a finger still turns cards.

r[app.tilt.rest]
A phone that is held still means straight on after about a second, however it is held.

## When the app stops opening

r[app.expiry]
The settings tell the day on which iOS stops opening the app: the end of its profile or of the certificate that signed it, whichever is first. If the app can't find that out, they say so.

r[app.reminder]
If the player wants it and iOS allows it, the phone reminds them at 10:00 two weeks before the app stops opening. If it is too late for that, it does so at 10:00 on the next day, as long as the app still opens then.

r[app.reminder.ask]
iOS asks whether the app may send notifications only once the player switches the reminder on.

r[app.reminder.once]
However often the app is started, one reminder comes per date on which it stops opening, unless the player switches it off and on again. A build with a later date moves the reminder once it is started.
