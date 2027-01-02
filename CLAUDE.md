# Celadon

A web game for one player, with an iPhone app: opening booster packs of the first Pokémon TCG sets, paid with daily tickets and with coins from Todoist tasks and duplicate cards. Go server in `cmd/server` and `internal/`, web game in `web/`, iPhone app in `ios/`.

## Hard rules

- **Never commit a card, wrapper, card back, set icon or logo image**, also not in tests or screenshots. They are copyrighted. The foil masks are outlines and may be committed.
- The repository is public, and so is every branch, commit, pull request and CI log. Never put a secret in them, or anything about the server that somebody runs Celadon on.
- Other people run their own copies, from the published image. Never edit a migration that was released, and don't rename or remove an environment variable, a metric or a path in the image (`/bin/celadon`), or change a default.
- The database has the IDs of sets, wrappers and cards. Never rename or remove one that was released.
- A pull request that changes something for the people who run or play a copy adds an entry to `CHANGELOG.md` under `Unreleased`. Others add none. The `write-changelog` skill says how.
- Pushing a version tag such as `v1.2.3` is a release, and publishes the image. Only do it when asked to.
- Ask before adding a dependency that ships to the browser. Its licence has to be passed on with the image, so add it to `licences` in `nix/web.nix`. What derives from others' work goes into `NOTICE.md`.

## Commands

```bash
nix develop            # the tools, or use direnv
just run               # builds the frontend and starts the game from source on http://localhost:8080
just demo              # the game at localhost in a prepared situation, away from real data
just shots             # lists the scenes that it plays in headless Chrome to take pictures
just ios-check         # the iPhone app's tests and build. This and the other ios recipes need `nix develop .#ios`
just ios-measure       # how smooth the app is on the connected iPhone. Ask the user first, and run `just ios-phone` after it
nix flake check        # vet, all Go tests, the frontend's type check and tests, and on Linux the image
go tool sqlc generate  # after changing SQL
go tool goose -dir internal/db/migrations create <name> sql
```

The `producing-ui-evidence` skill says how to use the demo and the scenes. Use it to check and show every change to what a player sees, and start before you change the code.

## Where things are written down

- `docs/behaviour/` has the rules: what must be true for the player or another program, a file per area. Read the area's file before you change what it does. They cover the server and the iPhone app. A rule about the app holds for the same feature of the web game too. What only the web game does has no rule.
- `docs/decisions/` has the reasons for decisions that look as if they could be undone. What they are about links to them.
- `CLAUDE.md` in `internal/`, `web/` and `ios/` has what goes wrong there. The rest is in comments, and `README.md` is for the people who run a copy.

How to keep them:

- A change to behaviour changes its rule, the code and the tests together. A rule says one thing that a test can check, without reasons. Its ID stays when its words change. In `store.md` its version goes up then, as in `r[store.purchase.repeat+2]`. Raise a link to it only after checking that the code or the test there does what the new words say.
- **Never adjust a rule to fit the code.** If they differ, ask the user which one is right.
- A decision gets a record only if a sensible agent might undo it and the code doesn't show why. Link it from where that would happen. Its front matter has the `date`. Records are never rewritten: a newer one replaces an old one, which gets the newer's file name as `superseded-by` in its front matter.
- A new line in a `CLAUDE.md` needs the user's agreement. It has to be something that an agent who reads the code would still get wrong.

## Go

- Errors come from `github.com/samber/oops`: `oops.Wrapf(err, "context")` around an existing one and `oops.Errorf` for a new one, never `fmt.Errorf`. What sqlc generates is the exception.
- A new setting goes into the struct in `cmd/server/config.go`, is validated in `LoadConfig`, and is listed in `README.md`.

## Misleading

- A new file has to be known to git (`git add`) before Nix sees it.
- Nix builds the server and the image for x86_64 Linux only, so `nix flake check` on a Mac says nothing about the image.
- After a change to Go's dependencies, put the hash that the failed build prints in `vendorHash` in `nix/default.nix`.
- The web game and the iPhone app are the same game twice. Most of `ios/Kit/Sources/Game` is ported from `web/src`, and tests compare the two.
