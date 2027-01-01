# The API

What the server answers to the web game and the iPhone app. Examples of every answer are in `internal/http/testdata/answers`.

## Promises

r[api.additive]
The API never changes or loses a request, a field or a code that was released. It may gain some.

r[api.app.newer-fields]
The app ignores fields that it doesn't know, and does without those that a later version of the server added.

r[api.app.unknown-values]
The app shows a card whose rarity or type it doesn't know, a set whose ID it doesn't know, and a foil whose name it doesn't know.

r[api.errors]
A request of the API that is refused is answered with a JSON object whose `error` is a code, or words if the request can't be right. An address or a method that the API doesn't have gets a plain 404 or 405.

r[api.errors.internal]
An unexpected error in a request of the API is answered with 500 and the code `internal`, and its details are only in the log.

r[api.repeat]
Every `PUT` and `DELETE` can be repeated, and has the same effect as once.

r[api.not-stored]
Every answer of the API with a JSON body says that no cache may keep it.

r[api.missing-images]
The address of an image is left out until the server has downloaded the image.

## The game

r[api.home]
`GET /api/home` tells the waiting and the half-open packs, the tickets and when the next one comes, the coins, the store with its lanes, its price and the next purchase number, and how far the player is with every set.

r[api.home.sync]
`GET /api/home` tells how the Todoist sync is going, and leaves that out if the server has no token.

r[api.home.half-open]
For a half-open pack, `GET /api/home` tells only its ID, its set, its wrapper, the back of its cards, how many cards it has and how many were turned over.

r[api.purchase]
`PUT /api/purchases/{number}` with `{"set", "payment"}` takes the front pack of the set and returns it, if the number is the next one. The payment is `ticket` or `coins`.

r[api.purchase.refused]
A purchase is refused with 409 and the code `no_ticket`, `too_few_coins` or `taken`, and with 400 if its number or set can't be right. A new one is also refused with 400 if its payment can't be right or its set is locked.

r[api.opening]
`PUT /api/packs/{id}/opening` opens a waiting pack and returns it with its cards. `GET` returns one that was opened.

r[api.opening.not-found]
A pack that doesn't exist is answered with 404 and the code `not_found`, and so is one that isn't open by every request but the one that opens it.

r[api.opening.invalid]
A request about a pack whose ID isn't a number is refused with 400.

r[api.opening.seen]
`PUT /api/packs/{id}/opening/seen` with `{"seen"}` saves how many cards were turned over. A number that the pack can't have is refused with 400.

r[api.opening.finished]
`PUT /api/packs/{id}/opening/finished` finishes the pack, and answers without content.

r[api.collection]
`GET /api/collection` tells for each set of the server how many cards it has, how many of them the player has and whether its binder opens. It also has the icons by the ID of their set, those of sets still to come included.

r[api.binder]
`GET /api/collection/{set}` has a pocket per card, with `owned` only for those that the player has. A set that is locked or unknown is answered with 404.

## Notifications

r[api.notifications.key]
`GET /api/notifications/key` tells the public key that browsers subscribe with, and leaves it out if the server sends them no notifications. `sendsToApp` is `true` if it sends them to the iPhone app, and left out otherwise.

r[api.notifications.subscription]
`PUT /api/notifications/subscription` saves a browser's subscription, in the form of its `toJSON()`, and refuses one that can't be right with 400. `DELETE` removes the one with the `endpoint` in its body.

r[api.notifications.device]
`PUT /api/notifications/device` with `{"token", "environment"}` saves a phone with the app, and refuses one that can't be right with 400. `DELETE` removes the one with the `token` in its body.

r[api.notifications.off]
If the server sends no notifications to browsers, requests about a subscription and its test are answered with 404 and the code `no_notifications`. So are those about a phone with the app and its test if it sends none to the app.

r[api.notifications.test]
`POST /api/notifications/test` sends a test to the subscription with the `endpoint` in its body, and then answers with `isTaken`, and with the push service's `reason` if it gave one.

r[api.notifications.device.test]
`POST /api/notifications/device/test` sends a test to the phone with the `token` in its body, and then answers with `isTaken`, and with the push service's `reason` if it gave one.

r[api.notifications.test.refused]
A test fails with 404 and `not_subscribed`, 409 and `test_underway`, 502 and `no_answer` if the push service didn't answer, or 503 and `stopped` if the server shut down.
