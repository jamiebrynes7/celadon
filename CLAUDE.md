# Celadon

Last verified: 2027-01-01

A web game for one player, with an iPhone app: opening booster packs of the first Pokémon TCG sets. You get a ticket a day, and completed Todoist tasks and duplicate cards earn coins. The store sells a pack for a ticket or for coins, and every pack is saved. The sets unlock one after the other, each by collecting every common and uncommon of the one before.

**Never commit a card, wrapper, card back, set icon or logo image**, also not in tests or screenshots. They are copyrighted. The foil masks are outlines and may be committed.

The repository is public, and so is every branch, commit, pull request and CI log. Never put a secret in them, or anything about the server that somebody runs Celadon on.

Other people run their own copies, from the published image. Never edit a migration that was released, and don't rename or remove an environment variable, a metric or a path in the image (`/bin/celadon`), or change a default.

Every pull request adds an entry to `CHANGELOG.md` under `Unreleased`, without exception. The `write-changelog` skill says how.

```bash
nix develop            # the tools, or use direnv
just run               # builds the frontend and starts the game from source on http://localhost:8080
just demo              # the game at localhost in a prepared situation, away from real data
just shots             # lists the scenes that it plays in headless Chrome to take pictures
just ios-check         # the iPhone app's tests and build. This and the other ios recipes need `nix develop .#ios`
just ios-measure       # how smooth the app is on the connected iPhone, with the demo's packs. Ask the user first, and run `just ios-phone` after it
nix flake check        # vet, all Go tests, the frontend's type check and tests, and on Linux the image
```

A new file has to be known to git (`git add`) before Nix sees it.

The `producing-ui-evidence` skill says how to use the demo and the scenes. Use it to check and show every change to what a player sees, and start before you change the code.

## Layout

- `cmd/server` is the server, `cmd/catalogue` writes the card data, and `cmd/demo` is the demo, which isn't in the image. `internal/` has the server's packages, and `web/` the frontend, with the scenes in `web/shots`. `ios/` is the iPhone app.
- `nix/` builds the server, the frontend and the image, for x86_64 Linux only. After a change to Go's dependencies, put the hash that the failed build prints in `vendorHash` in `nix/default.nix`. The frontend's hashes come from `package-lock.json`.
- CI (`.github/workflows/ci.yml`) runs `nix flake check` and, on a Mac, `just ios-check` for every pull request and for `master`. A tag such as `v1.2.3` runs the flake's checks again and then publishes `ghcr.io/jamiebrynes7/celadon:1.2.3` (`publish.yml`). Nothing else publishes. Pushing a tag is a release, so only do it when asked to.
- `NOTICE.md` says what the MIT licence doesn't cover: the card data and the foil masks, and has the notice of Three.js, which the app's renderer derives from. Add anything else that derives from others' work to it.

## Go conventions

- Configuration: `github.com/kelseyhightower/envconfig` with the prefix `CELADON_`, in the struct in `cmd/server/config.go`. `LoadConfig` validates it. The settings and their defaults are listed in `README.md`, so add a new one there.
- Errors: `github.com/samber/oops`, with `oops.Wrapf(err, "context")` around an existing error and `oops.Errorf` for a new one, never `fmt.Errorf`. `errors.Is` and `errors.As` work as usual. What sqlc generates is the exception.
- Database: sqlc makes the queries' code and goose runs the migrations, which are embedded in the binary and run at every start. After changing SQL, run `go tool sqlc generate`. `go tool goose -dir internal/db/migrations create <name> sql` makes a migration.

## Server

- `internal/catalogue` has a file and a folder per set, with its cards, what a pack holds, the wrappers, the foil's name and the masks. `cards.json` is written by `go run ./cmd/catalogue`, never by hand. Cards are identified by ID (`base1-4`), never by name: from Jungle on, a holo and its non-holo have the same one.
- `Sets()` there lists the sets in the order that they unlock. Being in it means that the server knows a set, not that the player has it.
- `internal/game/unlock.go` decides which sets are unlocked. That isn't stored, because it follows from the finished packs. An open pack doesn't count, or it would give its cards away. A set's first pack is a gift: a row in `packs` with the source `unlock` and the set's ID as its key, added in the transaction that finishes the pack. It is no purchase, so it uses no number. The start unlocks too, for a set that was added after the one before it was complete.
- `internal/game` holds the rules. A job (`daily.go`) grants the daily tickets, at start and at every 05:00 in UK time: one for every date from the first one's to today that has none, so days the server was down are made up for. A day begins at 05:00, so before that it's still the day before. Opening a pack draws its cards and saves them in one transaction, so the wrapper never says anything about them. Doing it again returns the same cards.
- `internal/game/holo.go` guarantees a holo after 9 opened packs in a row without one, of whichever sets. That isn't stored, because it follows from the opened packs. Half-open ones count, so nothing may tell that a holo is due: not the page, the API, a metric or the log.
- `internal/game/store.go` is the store. It has a lane per unlocked set, in the order of `Sets()`, and the `lanes` table remembers the wrapper in front of each. Taking a pack pays for it, saves it with that wrapper and draws the next front one, all in one transaction. `UnlockSets` fills the lane of a set as it is unlocked.
- Purchases are numbered from 1 without gaps, however they are paid, and home tells the page the next number. So a number stands for one state of the wall. Asking again for a number that was used returns the pack it took if the set is the same, and pays nothing. For another set it is refused as `taken`, because the player saw a different pack.
- The `tickets` table is a list of what came and went, like `coins`: `daily` by date, `pack` by purchase number, and `opened` and `returned` from the update that brought the store.
- `internal/todoist` reads completed tasks every 5 minutes and hands them to the game as IDs and times. Nothing else knows Todoist's format, and task names are never decoded, stored or logged. Each read starts a week before the last one that worked, for tasks completed offline, and saves nothing unless every page arrived.
- `internal/game/coins.go` pays 12 coins per completion. The `coins` table is a list of what was earned and spent, and the balance is its sum, never stored and never below zero. Amounts are written down per row, so new prices leave old rows alone. Todoist's event ID keeps a completion from being paid twice, and those from before the first read that worked earn nothing. A new way to earn or spend gets its own `source`.
- `internal/game/duplicates.go` has what a duplicate earns by rarity. It is paid when its pack is finished, not when it is opened, so that home's balance gives no unseen card away. The key is the pack's ID and the card's position, such as `12:4`. At the start, the server pays for duplicates of packs that were finished before duplicates earned anything. A new rarity needs a value there, or packs with it can't be opened.
- What comes while the player may be away is told to their devices: a ticket when it is granted, and coins that lift the balance past another multiple of a pack's price. `internal/game/news.go` decides that in the transaction that saves it, and tells the `News` after the commit. The game knows nothing about push. A new source of coins that arrive while the player is away goes through `earnAway`. Duplicates don't, as those are earned in front of the player, but they count towards the balance.
- `internal/notify` writes the messages and sends them as [declarative web push](https://webkit.org/blog/16535/meet-declarative-web-push/), which iOS shows without a service worker. It keeps one message per kind, tickets and coins, and a newer one replaces it while it waits here. Apple keeps every message that it took, so a phone that was offline may show two of a kind: messages have no `Topic`, because Apple refused ours with `BadWebPushTopic`, and others report that it refuses every one. What fails for now is tried again for 51 minutes, then dropped. Waiting messages are lost in a restart. A 404 or 410 deletes the subscription. `celadon_notifications_dropped_total` and the log tell why a device stayed quiet.
- The settings page can ask for a test message, which `internal/notify/test.go` sends to that device only, 10 seconds later, so that the player can close Celadon first. iOS then cuts the connection, so a test goes by the time that `Run` lasts and never by the request's context. The request stays open for the outcome, so `TestTakesAtMost` has to stay below the HTTP server's write timeout. A test is sent once, and logged and counted like other messages.
- The key that signs messages is made at the first start with `CELADON_PUBLIC_URL` and kept in `push_key`. Devices subscribe with it, so with another key every one of them has to subscribe again, which may take the player's tap.
- The server sends requests to whatever endpoint it has saved, so only `https` addresses under `push.apple.com` are. An endpoint, the browser's keys and the signing key are secret: the log names a device by a hash, and errors are stripped of the address. Apple gets Celadon's address as the contact, never an email address.
- `/metrics` is for Prometheus. `celadon_todoist_last_sync_success_timestamp_seconds` is when a read last worked, or the server's start if none ever did, and is left out without a token. `celadon_images_missing` stays above 0 while images can't be downloaded. People may have alerts on these.
- The update that brought the store can't be undone. To go back to a version from before it, restore a snapshot of the database from before it too, because the older server can't read the new one.
- `internal/game/collection.go` works the collection out from the opened packs. A card of a half-open pack counts only once it's turned over, and nothing else may tell that it's there: not a count, not `isNew`, not the server's answer. A missing card comes without its ID and pictures.
- `internal/catalogue/symbols.go` has the icons on the binders' spines, also of sets that are still to come. Base Set never had one, so the page draws a Poké Ball.
- `internal/db` is SQLite with sqlc and goose. It stores the IDs of sets, wrappers and cards, so never rename or remove one that was released. The collection isn't stored, because it follows from `opening_cards`.
- `internal/pack` draws a pack from a set and a `*rand.Rand`, and touches nothing else.
- `internal/images` downloads originals, converts them with `cwebp` and serves them. A stored file's name has a hash of how it's made, so changing a size or quality makes it again (the old file stays). A served name has a hash of the content, so browsers keep it for good.
- The API is in `internal/http/openings.go`, `collection.go` and `notifications.go`, mirrored in `web/src/api.ts` and in `ios/Kit/Sources/Game/Answers.swift`. Image URLs are left out while an image is missing.
- The API may gain things, but never change or lose any, because an app on a phone is updated later than the server. `TestExamples` keeps an example of every answer in `internal/http/testdata/answers`, and the Swift tests read them. After a change that is meant, run `go test ./internal/http -run TestExamples -update`, and give the new field to `Answers.swift`, as an optional: an app may also be newer than the server.

| Request | |
|---|---|
| `GET /api/home` | the waiting packs with their wrappers, the half-open ones, the tickets and when the next one comes, the coins, the store's lanes, price and next purchase number, every set with how far the player is with it, and how the Todoist sync is going (left out without a token) |
| `GET /api/collection` | the sets the server knows with how many cards are owned and whether their binder opens (`canOpen`), and the icons by set ID |
| `GET /api/collection/{set}` | a pocket per card in number order, with `owned` only for those the player has seen. 404 for a locked set |
| `PUT /api/purchases/{number}` | takes the front pack of `{"set", "payment"}`, where the payment is `ticket` or `coins`, and returns it. 409 with the code `no_ticket`, `too_few_coins` or `taken`, 400 if the number is past the next one or the set is locked |
| `PUT /api/packs/{id}/opening` | opens a waiting pack. One that is open already is returned as it is, so a request can be repeated |
| `GET /api/packs/{id}/opening` | an opened pack, to carry on with |
| `PUT /api/packs/{id}/opening/seen` | how many cards are turned over. It never goes back |
| `PUT /api/packs/{id}/opening/finished` | the summary was reached, which pays for the duplicates and unlocks the next set if it is complete |
| `GET /api/notifications/key` | the public key to subscribe with, left out if the server sends no notifications |
| `PUT /api/notifications/subscription` | saves a browser's subscription, as its `toJSON()` gives it. It can be repeated |
| `DELETE /api/notifications/subscription` | removes the one with this `endpoint`, which is in the body so that no log has it |
| `POST /api/notifications/test` | sends a test to the saved subscription with this `endpoint` after 10 seconds, and then answers with `isTaken` and the push service's `reason` if it refused. 404 with the code `not_subscribed`, 409 with `test_underway`, 502 with `no_answer` if the push service didn't answer, or 503 with `stopped` if the server shut down |

The environment variables are listed in `README.md`. Without `CELADON_PUBLIC_URL`, the settings page says that notifications aren't available. Without `CELADON_TODOIST_TOKEN`, it says nothing about Todoist, and coins can still be spent.

## Frontend (`web`)

```bash
npm ci && npm run check && npm test && npm run build   # in web
CELADON_WEB_DIR=web/dist go run ./cmd/server           # in the root
npm run dev                                            # in web, optional, uses that server's packs
```

`src/game.ts` runs one scene of phases: the Collection tab (`src/collection/`), the Packs tab (`src/home/`) and the Store tab (`src/store/`), then an opening (`src/opening/`) of pack, stack (which ends in the reveal) and summary, and Packs again. `World` holds what they share. Without WebGL, `flat.ts` is the same game as a list with buttons, and Three.js isn't loaded.

- `src/session.ts` is all that both games do with the server: taking and opening packs, saving progress, and what is on home. It follows the page's own doings, so home is right before the server has answered. Only which pack comes next in a lane waits for the server.
- A purchase goes by the number that came with the pack on screen (`FrontPack`), never by a newer one, because by then another pack is in front. A lane's `lastPurchase` tells whether its front pack is still the same one, as the next may have the same wrapper.
- The pack in the store's front is the one that lands under Packs, and the pack you drag on home is the one that opens: `HomePhase.handOver` gives its mesh to `PackPhase`.
- On Packs, a wooden table (`home/table.ts`, whose wood the shelf shares in `gl/wood.ts`) has the packs and the ball (`gl/ball.ts`) on it. `home/catcher.ts` is what the ball does with a pack, and `home/catch.ts` when: a pure timeline, so that Node can test it.
- `Catch` is told only that the server has answered, never what's in the pack. Keep it that way: nothing before the first card may hint at the cards, so it's always three wobbles and the same light. The ball doesn't burst before the answer, and stays shut and glows until it comes. If opening fails, it lets the pack out.
- The ball catches every sealed pack, also one that was left before its first card was turned, and the burst leaves only its cards. A torn pack was caught before, so the ball just passes it on, and the cards come out of the wrapper (`PackPhase`).
- The table, the shadows and the veil of darkness are blended but marked as opaque, because Three.js draws everything opaque first, and a torn pack among them clears the depth buffer. Their groups' `renderOrder` puts them below, between and above the packs. The canvas is see-through to the page, so a blended layer has to leave its alpha right, or its outline shows.
- An opening starts at the first card not yet seen, or at the summary if there is none.
- Nothing may tell a new card from a duplicate while it is face down, also not by moving. `Card.showsFace` says when its back is out of view. The last card's mark waits until its spin is over.
- Once a pack is finished, `home/balance.ts` counts its coins into the balance one by one.
- The gear on every tab opens the settings page (`src/settings.ts`), a dialog that covers the tab. How the Todoist sync is going shows only there, also when it's broken, because the user wants no warning on the tabs. The server decides when it's stale (`internal/game/sync.go`).
- The 3D game stands still behind the settings page, so the tab is as it was afterwards. News that comes in meanwhile only reaches the page itself, and the tab gets it once the page closes.
- `settings.addSwitch` adds a switch with a line of explanation, and `addButton` a button. The tilt's is added in `game.ts`, so the list without WebGL has none.
- `src/notifications.ts` is the notifications' switch, added in `main.ts` for both games. It shows whether the device has a subscription, and every start and every look at the page sends that to the server again. Celadon never offers notifications by itself. Like the tilt's question, `turn` has to subscribe in the tap's handler before any `await`, so the server's key is fetched beforehand. The button for a test shows only while the switch is on. A connection that broke after the page was out of sight is no failure there, because the server sends the test anyway.
- A notification leads to `/?tab=store`. `src/entrance.ts` reads that and removes it from the address, so that a later reload starts on Packs.
- `home/visits.ts` asks the server for home every minute while it's on screen, so new coins and packs appear on their own.
- `home/layout.ts` and `store/layout.ts` place everything for any screen, and have tests that share the sizes in `screens.ts`. Packs lie in a pile per set (`home/piles.ts`), of which three are drawn. The newest is on top, and it's the one that opens. On a tall screen, a row that doesn't fit scrolls sideways (`scroll.ts`, which the store uses too), and only a drag upwards takes a pack.
- `store/stock.ts` hangs plain dark sheets behind each front pack, so that a peg looks stocked without promising a wrapper. The next pack comes out of that shade. Packs are the dearest thing to draw, so don't hang real ones there.
- `store/coming.ts` lists the sets that the server doesn't have yet. They and the locked ones hold a "Coming soon!" hanger. The back of the next one says how many cards it still takes, and only the server counts those, by what was turned over.
- `store/arrivals.ts` decides which sets still have to arrive in the store: those whose gift waits and that this browser hasn't shown (`localStorage`). Until one was shown, home is drawn as it was before it. So the arrival isn't lost with an answer or a closed page, and isn't played on every visit. `Game.showHome` goes to the store for it, and `StorePhase.receive` plays it: the hanger drops off, and the gift swings onto the peg and hangs there until it's tapped. Leaving the store takes it too, once the hanger has dropped. Before that, the set arrives on the next visit.
- A page of the binder is one mesh with its nine cards painted on one texture (`collection/page-art.ts`), and only a card that is held up is a real `Card`. Only pages next to the open ones have a texture.
- `collection/turning.ts` bends a page: its outer edge follows the finger, and the side at the rings stays behind. The curve is there twice, as `bent` and for the shader as `BENT`, so change both together.
- A binder opens if the server says `canOpen`, which follows from `progress` in `unlock.go`. The locked sets and the ones from `store/coming.ts` are grey. A set that was just unlocked stays grey until it has arrived in the store (`Arrivals.shelfBefore`).
- A closed binder's cover is seen from its very edge. `polygonOffset` has no limit at that angle and would draw it through everything in front.
- Packs are drawn in the order of `Pack.order`, not by depth, because a torn one clears the depth buffer.
- `updates.ts` loads a new build once the page is looked at again (`look.ts`), because an app on the home screen stays in memory for days. It compares the script and the style that `/` names with its own. It only reloads after 5 quiet seconds, and once at most for the same step from one build to another, unless the new page never came. `isQuiet` of both games says when nothing would be interrupted, so anything new that takes the player's attention or is being saved belongs in there. That includes what the player left open, such as a binder, even if the update then has to wait for days. The build fails if it doesn't recognise the names of its own files. A change of only `index.html` isn't noticed.

- `gl/pack.ts`, `gl/card.ts`, `gl/stage.ts`, `gl/foils.ts` and `motion.ts` were tuned with the user on their phone. Don't change their numbers without showing them.
- What a press means is decided in `gestures.ts`, which has no DOM or Three.js, so that Node can test it.
- The foil draws its back sheet, then the cards, then clears depth, then its front sheet. That keeps the cards from poking through, so don't fix that by resizing.
- Motion needs HTTPS. A phone held still always means straight on.
- iPhones also ask the player, once per launch: iOS forgets the answer when the app closes, and nothing can change that. Nothing asks at launch. `Tilt.ask` (`src/tilt.ts`) is called when a pack is let go of to be opened and when a card is held up, and nothing waits for the answer. It has to be called in the event's handler before any `await`, or iOS refuses it. Then the next such moment tries again, and so does a tap during an opening, as letting go after a drag may not count as a gesture. After a no, only the next launch asks again.
- The tilt switch is kept in `localStorage` and shown on touch devices with motion. While it's off, iOS is never asked. Switching it on lets iOS ask right away.
- Imports name the `.ts` file, and only erasable TypeScript is allowed, because Node runs the tests from the source.
- Ask before adding a dependency that ships to the browser. Its licence has to be passed on with the image, so add it to `licences` in `nix/web.nix`.

## On the home screen

`public/manifest.webmanifest` makes the page an app without the browser's bars. There is no service worker, on purpose, so that nothing holds on to an old version. Notifications don't need one either: the page subscribes through `window.pushManager`, which only an installed app has on an iPhone.

- Don't add `apple-mobile-web-app-status-bar-style` with `black-translucent`. On iOS 26 and 27 the page is then too short by the height of the status bar, with a strip at the bottom that it can't draw on (WebKit bugs 301994 and 313800), and iOS blurs its top. Without it, the page starts below the status bar and `innerHeight` fits. iOS colours the bar like the page and picks readable text. So in the installed app everything at the top starts in `--night` (`display-mode: standalone` in `style.css`).
- iOS reads such settings only when the app is added, so remove it from the home screen and add it again to see a change.
- `ui.edges` has what the home bar and the notch cover, which is what `env(safe-area-inset-*)` says, for the 3D layouts. `ui.tabs.height` includes the home bar.
- `just shots` takes its pictures with the home bar, 34 at the bottom of 402x812. An iPhone on its side is 874x402, with 62 at the sides and 20 at the bottom.

## iPhone app (`ios`)

SwiftUI for the ordinary screens and Metal for the game, for iOS 27, in portrait only. It has the Packs tab, the opening, the Store tab, the Collection tab and the settings page. Notifications from the server are only in the web game so far.

`ios/Kit` is a Swift package, whose targets keep things apart:

- `Drawing` has `Picture`, the value that says all that one frame shows.
- `Game` makes it. It is ported from `web/src`, with the same names and numbers, and knows no screen, clock, sensor or network: they are handed in. `GameModel` is the entry: what the tabs share and what follows from what, in which order. Its `Tabs` has the collection (`CollectionPhase`), the table (`HomePhase`), the store (`StorePhase`) and the opening, as one picture. Each tab is a `TabPhase`, and the one in front gets the finger. `CollectionPage`, `TablePage`, `StorePage` and `Page` are the words and buttons around it, and `Session` is what the server is told.
- `Rendering` draws a `Picture` and knows nothing of the game.
- `Client` talks to the server and keeps its pictures. `ServerFolder` is all that the phone keeps of one server, with which sets have arrived in the store and the page that each binder was left at.
- `Phone` has what belongs to the phone whichever server it plays on: the switches (`PhoneSettings`, in `UserDefaults`), when the app stops opening (`Expiry`) and the reminder of it (`Reminder`, `ReminderPlan`). It knows neither the game nor iOS's notifications, which are handed in.

`ios/App` has the screens, Core Motion, haptics and iOS's notifications. `Stage` ties them to the `GameModel`, and has no rules of its own: what can be tested goes into the Kit. `project.yml` makes the Xcode project, which git ignores: change that, never the project.

- Rules stay on the server. The app never works out a price, a draw or an unlock.
- What the web game may not tell of a face-down card, the app may not either. `OpeningTests` compares two packs that differ only in what is still hidden, from the table on. The ball's haptics are the same for every pack too.
- `HomeLayout`, `StoreLayout`, `ShelfLayout`, `BinderLayout`, `Turning`, `Catch` and `ComingSet` are `home/layout.ts`, `store/layout.ts`, `collection/layout.ts`, `collection/turning.ts`, `home/catch.ts` and `store/coming.ts`. `WebTests` compares them with `web-numbers.json`, which `node ios/scripts/web-numbers.ts` writes from the web game's own code. `just ios-check` fails if that is out of date: write it again, and port the change.
- A picture has any number of packs, drawn in the order of `order`, as on the web: a torn one with cards clears the depth buffer. The veil has an order too, and lies over the packs below it.
- The app draws below the status bar, so `Viewport` has what is covered at the top and the bottom. With the web's `tabs` as `bottom`, everything lies where it does there.
- The collection and then the store are drawn before everything else, and the depth is cleared after them, so that they can slide past the table.
- Nothing about a purchase is kept on the phone. Which sets have arrived is, by the server's address (`Arrivals`), apart from what browsers remember.
- Each tab has a `MetalView` of its own, and all show the same game. One that comes into view draws its first picture at once, or the tab would flash dark.
- `MetalView` draws by a `CAMetalDisplayLink`. With a `CADisplayLink` every switch between tabs stuttered, which only a phone shows: while the glass of the tab bar moves, iOS takes up to 10 ms to put a screen together and holds on to each drawable for longer, so the main thread waited for one. While such a link is there, the layer's own `nextDrawable` throws.
- `MetalView` draws 30 frames a second while `isResting`, and none while nobody sees the tab. Anything new that moves has to count in there.
- How a page bends is in `PageCurve` alone, by which the finger turns it and `Shapes.leaf` draws it. The web has that twice.
- The binder's spines, covers and pages are painted from the server's pictures (`BinderArt`), off the main thread. Whoever needs a picture only for a while, such as a page or a held card, gets it from the `Gallery` and gives it back there, and `GameModel` keeps what something else still uses. `Art.isPaintedAhead` tells which are never painted by a frame: until they are there, nothing is drawn.
- The count above each binder on the shelf is the app's own. The web game shows it only under the mouse or the keyboard.
- Over an open binder is one row with the way back and the count, without the balance and the gear. The user chose that over the web's header.
- The gear opens `SettingsView`, and the question for another address lies over that. While the game is covered, `GameModel` takes no steps and shows no news, and no frame is drawn. The settings still hear how the sync is going. `SyncWords` is `home/sync.ts`, which `WebTests` compares.
- The app stops opening when its profile or the certificate that signed it ends, whichever is first. Apple documents the profile's end, and says nothing about a development certificate's, so the app shows the earlier one.
- The reminder is planned anew at every start and every return to the app, under one ID. `ReminderPlan` is kept, or it would be for tomorrow at every start in the last two weeks.
- Xcode puts the profile that this Mac has into every build until it ends, so installing again doesn't move the date by itself. `phone.sh` takes that profile away when it has less than 60 days left, and Xcode then gets a fresh one. It deletes the app that was built before, because Xcode would otherwise change the profile in it without signing it again. A new certificate has to be made by hand, and the script says when. It prints only dates, and Xcode's own words go to `ios/build/phone.log`, as they may have IDs and names.
- The version is the last release's, with the commit. `project.sh` writes both. iOS's own version number stays at 1.0, or an update might count as older than the app on the phone.
- `Shelf` is all that the server said of the collection, as plain values.
- `GameModel.live` asks for news as `home/visits.ts` does.
- Everything drawn in 3D needs a `Page.Button`: VoiceOver and the scenes press those.
- An unknown rarity, foil or field from the server must never stop the app.
- Metal's screen has y downwards, so `dfdy` is negated. `smoothstep` with reversed edges is undefined in Metal.
- Nix sets `SDKROOT` and `DEVELOPER_DIR` to its own old SDK, which breaks `swift` and `xcrun`. The `ios` shell unsets them.
- The build stops with any Xcode but the one in `.xcode-version`.
- `~/.config/celadon/Signing.xcconfig` says who signs the app. Its values never go into the repository or a log. Simulator builds don't use it.

## Icon

The user chose the icon, so don't redraw it. `public/favicon.svg` is the drawing for tabs, and `icons/home-screen.svg` the one for the iPhone's home screen, which is square and opaque because iOS rounds the corners itself. `node scripts/icons.mjs` makes the ICO and PNGs in `public/` from them, and the iPhone app's icon, with `resvg` from the dev shell. The manifest's icons come from the home screen's drawing. The maskable one has it smaller, because a system may cut off all but a circle of 80% of the width.

- By Chromium's source, Chrome on iPhones ranks an SVG icon last, and doesn't try `/favicon.ico` by itself when the page links another icon. That it can't decode an SVG at all is likely but wasn't tested. So the page links the ICO and a PNG too.
- The ICO's link says only `32x32`, though it also holds 16 and 48. Otherwise Chrome on a computer may take it instead of the SVG. The SVG comes last, because the standard takes the last of equally good icons.

## Adding a set

Its ID is the one in [pokemon-tcg-data](https://github.com/PokemonTCG/pokemon-tcg-data), such as `base5`. IDs are stored in the database, so they are final once released.

1. Add the ID to the list in `cmd/catalogue/main.go` and run `go run ./cmd/catalogue`. Check the numbers per rarity against a card list. A rarity that is new needs a constant in `catalogue.go`, a duplicate's value in `duplicates.go`, and its place in `api.ts`. If its cards are holos, such as Team Rocket's secret Dark Raichu, they need foil as well: only `Rare Holo` has it now, in `Rarity.IsHolo`, `sets_test.go`, `internal/http/server_test.go` and `tools/masks.py`.
2. Find out what a pack held and how often its rare was a holo. `withoutEnergy` in `design.go` is the layout of Jungle and Fossil.
3. Find the wrappers in the folder of `wrapperURL` in `design.go`. Compare them by eye: the crimps should take up about 5% at the top and bottom, as the pack draws its own there.
4. Make the masks, as below.
5. Copy `base3.go`, fill it in, and add the set to the end of `Sets()`. `colour` is that of its binder: dark enough for gold letters, and unlike its neighbours and the wood. Its icon needs its ID in `symbols.go`. The cover has the icon and the name in gold, unless the set's logo (`logoURL`) is large enough for `logoHeight`. Those of Jungle and Fossil, 160 and 200 pixels wide, aren't. Only a set that comes after every released one may be added, or a set that the player has would lock again.
6. If its foil isn't `starlight`, add the pattern to `gl/foils.ts`, and show it to the user.
7. Remove it from `store/coming.ts`, which lists the sets that the server doesn't have. A different ID there would be the same set twice. `store/coming.test.ts` names the first one of that list.
8. Add it to the tables in `internal/catalogue/sets_test.go` and `internal/pack/pack_test.go`, and update the number of missing images in `internal/http/server_test.go` and the sets in `TestHome`. Run the tests.
9. Look at every wrapper on the 3D pack, front and back, at every holo, and at the binder: its spine, cover, first page and last page. The cards must be in number order, as the pockets are. To have them all, add a situation to the demo: `open` with 0 cards seen makes half-open packs of whichever cards you like. If the set before is complete in it, its first pack comes at the start.

An update downloads the new images, which takes a few minutes. If the user has completed the set before by then, the new one arrives when they next open the game.

Once the player has a pack of the new set, don't go back to a version without it: the server can't read that pack, so home fails.

## Foil masks

A mask is a 600x825 greyscale WebP, white where foil shows: the art window, minus the evolution badge, minus the Pokémon.

```bash
just masks base5        # every holo of the set, about half a minute each the first time
just masks base5 3 12   # only these numbers
```

It downloads the cards and the models to `~/.cache/celadon-masks`, and writes the masks to `internal/catalogue/<set>/masks`. For each it also writes a sheet to the cache with the art beside the mask laid over it, foil in magenta. Look at every sheet. Common mistakes are missing wings, limbs and tails, holes that should have foil, and backgrounds that count as part of the Pokémon.

Corrections go into `internal/catalogue/<set>/masks.json`, by the card's number. All points are in pixels of the 600x825 card, and an outline is a list of `[x, y]`:

- `"model": "isnet"` uses the other model. Try this first.
- `"figure"` and `"foil"` are outlines that are always the Pokémon or always foil.
- `"trace"` replaces what the model found with outlines drawn by hand, to within 5 pixels. GrabCut moves them to the edges in the picture.

`WINDOW` and `BADGE` in `tools/masks.py` fit the cards of 1999 to 2000. Neo's cards have another frame, so measure those first. Base Set's masks were made before this tool, so don't make them again.
