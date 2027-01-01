# The iPhone app

What belongs to the phone and the app as a whole. What the app does with packs, in the store, in an opening and in the collection is in the files about those.

## The server

r[app.server.ask]
At its first start, the app asks for the address of the server. It keeps one only if Celadon answers there.

r[app.server.https]
The app uses a server without https only if its address is the phone itself or on the local network: a private or link-local IP address, a name without a dot, or one that ends in `.local`.

r[app.server.change]
With another address, the app forgets all that it kept of the server before: its pictures, which sets have arrived, the pages that binders were left at and whether the player wanted its notifications. The settings of the phone stay.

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
An update of the app keeps the server's address, which sets have arrived, the pages of the binders, the settings and the switch for notifications.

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

## Notifications from the server

What they tell is in [notifications.md](notifications.md).

r[app.notifications.switch]
A switch in the settings has the server send its notifications to this phone. It is off at first and with another server, and the app remembers it for its server.

r[app.notifications.none]
If the server sends none to the app, the settings say so, and the switch is off.

r[app.notifications.declined]
If the player declined them in iOS, the switch is off, and the settings lead to where they can be allowed.

r[app.notifications.again]
While the switch is on and iOS allows them, the app gives the server the phone's current token at every start and whenever the player returns to it.

r[app.notifications.token]
The app never stores the phone's token.

r[app.notifications.last-turn]
The last turn of the switch counts, also if the answer to an earlier one comes late.

r[app.notifications.later]
If the server can't be told that the switch was turned, the settings say so, and the app tells it at its next start or the next return to it.

r[app.notifications.leave]
With another address, the app asks the server before once to forget the phone, if the switch was on.

r[app.notifications.test]
While the switch is on and the server has the phone, a button sends a test, and the settings say what became of it. That iOS cuts the connection once the app is closed is no failure.

r[app.notifications.tap]
A tap on a notification of the server leads to the store, also if the app was closed, and closes the settings. During an opening, and while the ball has a pack, it only shows the app.

r[app.notifications.open]
While the app is open, notifications show as banners.

## When the app stops opening

r[app.expiry]
The settings tell the day on which iOS stops opening the app: the end of its profile or of the certificate that signed it, whichever is first. If the app can't find that out, they say so.

r[app.reminder]
If the player wants it and iOS allows it, the phone reminds them at 10:00 two weeks before the app stops opening. If it is too late for that, it does so at 10:00 on the next day, as long as the app still opens then.

r[app.reminder.ask]
iOS asks whether the app may send notifications only once the player switches on the reminder or the server's notifications, whichever is first.

r[app.reminder.once]
However often the app is started, one reminder comes per date on which it stops opening, unless the player switches it off and on again. A build with a later date moves the reminder once it is started.

r[app.reminder.apart]
Switching the reminder off removes none of the server's notifications, and a tap on it only opens the app.
