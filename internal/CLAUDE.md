# Server

The rules are in `docs/behaviour/`. What goes wrong here:

- **The API only gains things**, because an app on a phone is updated later than the server. It is mirrored in `web/src/api.ts` and `ios/Kit/Sources/Game/Answers.swift`. A new field is an optional in `Answers.swift`, as an app may also be newer than the server. After a change that is meant, run `go test ./internal/http -run TestExamples -update`: the Swift tests read those examples.
- **Nothing may give away a card that is still face down**, and every new count, metric, log line and field can. That a holo is due tells something too, because half-open packs count towards it.
- What follows from the packs isn't stored: the unlocked sets, the collection, the packs without a holo. Nor is a balance, which is the sum of its table. Don't add a column for one.
- Cards are identified by ID (`base1-4`), never by name: from Jungle on, a holo and its non-holo have the same one.
- `cards.json` is written by `go run ./cmd/catalogue`, never by hand.
- A new source of coins gets its own `source`. If they arrive while the player is away, it goes through `earnAway`, or no notification tells of them.
- An endpoint, a browser's keys, a phone's token and the signing keys are secret. Name a device by `nameOf` in logs, and never wrap an `url.Error` of the push service, whose text has the endpoint or the token.
- Browsers subscribe with the key in `push_key`. With another one, every one of them has to subscribe again, which may take the player's tap.
- Task names from Todoist are never decoded, so that they can't end up in a log.
- To add a set, use the `add-card-set` skill.
