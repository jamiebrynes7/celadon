# Celadon

A web game for one player: open booster packs of the first Pokémon TCG sets in 3D, and collect the cards.

This is an unofficial fan project. It is not affiliated with, endorsed by or connected to Nintendo, Creatures, GAME FREAK or The Pokémon Company. Pokémon and the names of its characters are their trademarks.

You get a ticket for a pack every day. Duplicate cards earn coins, which buy more packs, and so do completed Todoist tasks if you connect it. Base Set comes first. Jungle and then Fossil unlock once you have every common and uncommon of the set before. One pack in three has a holo, and after 9 in a row without one, the next has one for certain.

## Before you run it

- **There is no login.** Whoever can open your copy plays as its player and can spend its tickets and coins. Put it behind something that controls access, such as a VPN or a reverse proxy that asks for a password, and never straight on the internet.
- **It is for one player.** Everybody who opens a copy shares one collection. A second player needs a second copy, with its own database.

## Run it

Celadon is a container image for x86_64 Linux. Images are tagged with their version, without the `v` of the git tag, and there is no `latest`. The [packages page](https://github.com/jamiebrynes7/celadon/pkgs/container/celadon) lists the versions once there are any. Until then, [build the image yourself](#build-the-image).

Put the version you want in the first line:

```bash
VERSION=...
docker run -d --name celadon --restart unless-stopped \
  --platform linux/amd64 \
  -p 127.0.0.1:8080:8080 \
  -v celadon-data:/data \
  -v celadon-images:/images \
  -e CELADON_DB=/data/celadon.db \
  -e CELADON_IMAGE_DIR=/images \
  -e CELADON_TZ_NAME=Europe/London \
  "ghcr.io/jamiebrynes7/celadon:$VERSION"
```

Then open <http://localhost:8080>. The first start downloads the pictures of the cards and packs from other sites, which can take a few minutes. Until a picture is there, the game does without it. `docker logs celadon` shows how it's going.

This only listens on the computer it runs on, which is enough for a reverse proxy there. To reach it over a VPN without one, put the computer's VPN address in place of `127.0.0.1`, and open Celadon at that address. If it isn't running after a reboot, Docker started before the VPN: `docker start celadon` helps. Don't leave the address out: with `-p 8080:8080`, everybody on your network can play. The tilt effect and notifications need https.

### What to keep

| In the container | |
|---|---|
| `/data` | **Keep and back up.** The database has every pack, card, ticket and coin, and can't be made again. |
| `/images` | Can be deleted while Celadon is stopped. The next start downloads the pictures again. |

Both need the two `-v` options and the two paths in the example. Without them, the database is inside the container and is lost with it.

To back up, stop the container first, so that the copy is complete. Each backup gets a folder of its own:

```bash
docker stop celadon
docker cp celadon:/data "./celadon-backup-$(date +%F-%H%M%S)"
docker start celadon
```

To put a backup back, copy it into a new volume, so that the database that is there now stays too. First remove the container, but not its volumes:

```bash
docker stop celadon
docker rm celadon
```

Then use the command from [Run it](#run-it) with two changes: `docker create` in place of `docker run -d`, and a volume with a name you haven't used yet, such as `-v celadon-data-2:/data`. Before the first start, copy the backup into it, with the name of its folder:

```bash
docker cp ./celadon-backup-.../. celadon:/data
docker start celadon
```

From then on, `celadon-data-2` is the volume to keep and to use after an update.

### Update

Make a backup, remove the container with `docker stop celadon` and `docker rm celadon`, and run the command again with the new version. The volumes stay. The [changelog](CHANGELOG.md) says what each version brings. A newer version may change the database at its first start, and an older version may not be able to read it after that. To go back, put the backup back as above, with the older version.

### Settings

All settings are environment variables. The image needs none of them, but set the first two as in the example.

| Variable | Default | |
|---|---|---|
| `CELADON_DB` | `./celadon.db` | the database file |
| `CELADON_IMAGE_DIR` | `./images` | the folder for the downloaded pictures |
| `CELADON_TZ_NAME` | `Europe/London` | your time zone, such as `America/New_York`. The daily ticket comes at 05:00 there |
| `CELADON_PUBLIC_URL` | | where you reach Celadon, for [notifications](#notifications) in the web game |
| `CELADON_APNS_KEY_FILE` | | the path of the `.p8` key, for [notifications in the iPhone app](#in-the-iphone-app) |
| `CELADON_APNS_KEY_ID` | | that key's ID |
| `CELADON_APNS_TEAM_ID` | | your team's ID at Apple |
| `CELADON_APNS_APP_ID` | | the app's ID, which is `BUNDLE_ID` in `Signing.xcconfig` |
| `CELADON_TODOIST_TOKEN` | | an API token, for [Todoist](#todoist) |
| `CELADON_COINS_PER_TASK` | `12` | what a completed task earns |
| `CELADON_PACK_PRICE` | `60` | what a pack costs in coins |
| `CELADON_LOG_LEVEL` | `info` | `debug`, `info`, `warn` or `error` |
| `CELADON_ADDR` | `:8080` | the address that the server listens on |
| `CELADON_WEB_DIR` | set in the image | the folder with the built frontend. Leave it alone in the image |
| `CELADON_TODOIST_URL` | `https://api.todoist.com` | only for development |

Metrics for Prometheus are at `/metrics`.

### Notifications

Celadon can tell you about a new ticket, and when you have coins for another pack. The web game and the iPhone app each have their own settings for it, and work without the other's. Both go through Apple's push service, so the server has to be able to reach `*.push.apple.com`.

#### In the web game

It needs `CELADON_PUBLIC_URL`, the https address where you open it, such as `https://celadon.example.com`, without a path. Without it the web game gets no notifications, and with an `http` address the server doesn't start.

They only go to Apple devices, and Apple gets that address as the sender's contact. On an iPhone, add Celadon to the home screen and open it from there. Then switch notifications on in its settings, behind the gear.

#### In the iPhone app

This is for the [app that you build yourself](#the-iphone-app), and takes a key from your Apple developer account:

1. On [developer.apple.com](https://developer.apple.com/account/resources/authkeys/list), under Certificates, Identifiers & Profiles and then Keys, make a key with the Apple Push Notifications service. Configure it for Sandbox, and for the whole team or for the app. An app that `just ios-phone` installed is signed for development, and only Sandbox reaches it.
2. Download the key, a file such as `AuthKey_ABC123DEFG.p8`. Apple gives it out only once. Its name has the key's ID.
3. Put it where only the server can read it, and set all four settings that begin with `CELADON_APNS_`. In a container, mount the file and give its path there, as in `-v /path/to/AuthKey_ABC123DEFG.p8:/apns.p8:ro -e CELADON_APNS_KEY_FILE=/apns.p8`.

Then switch notifications on in the app's settings. Without these settings the app gets none, and with only some of them, or a key that can't be used, the server doesn't start.

A key for Sandbox doesn't reach an app from TestFlight or the App Store, nor does one for Production reach an app signed for development. Only older keys work for both. With the wrong one, the test in the app's settings says `BadEnvironmentKeyIdInToken`.

### Todoist

This is optional. With an API token from Todoist's settings (Integrations, Developer) in `CELADON_TODOIST_TOKEN`, every task you complete from then on earns coins. Celadon only reads when tasks were completed, and never stores their names. The token gives access to your whole Todoist account, so keep it out of files that you share.

## Development

You need [Nix](https://nixos.org/download/) with flakes, on an Apple Silicon Mac or x86_64 Linux. In a fresh checkout, this builds the frontend and starts the game on <http://localhost:8080>:

```bash
nix develop --command just run
```

It keeps its database and pictures in the checkout, where git ignores them. If flakes aren't switched on, add `--extra-experimental-features 'nix-command flakes'` after `nix`.

To try a change without playing up to it, `just demo` starts the game in a prepared situation with a database of its own, and `just shots` takes pictures of it with an installed Chrome.

`nix flake check` runs all tests. [docs/behaviour](docs/behaviour) says what the game promises, [docs/decisions](docs/decisions) why some things are as they are, and [CLAUDE.md](CLAUDE.md) how to work on the code.

### The iPhone app

`ios/` has an app for iPhones with iOS 27, which so far has the Packs tab with the Poké Ball and the opening, the Store tab, the Collection tab, the settings and [notifications](#in-the-iphone-app). It isn't in the App Store, so you build it yourself, on an Apple Silicon Mac with the Xcode that `.xcode-version` names. `xcodes` in the shell below installs it.

The app is signed for your phone with your Apple developer account, added in Xcode's settings. Write `~/.config/celadon/Signing.xcconfig` with your team's ID and an ID for the app that nobody else uses:

```
DEVELOPMENT_TEAM = ABCDE12345
BUNDLE_ID = com.example.your-name.celadon
```

Connect the phone, trust the Mac and switch on the developer mode in the phone's settings. Then this builds, installs and starts the app:

```bash
nix develop .#ios --command just ios-phone
```

Xcode adds push notifications to the app's ID in your account by itself.

Apple lets an app that was installed like this open for a year at most. The app's settings say until when, and can remind you two weeks before. Run the same command again by then: it gets a new year from Apple once less than 60 days are left. If it says that your signing certificate ends, make a new one in Xcode's settings first.

At its first start, the app asks for the address of your server. That has to be https, unless the server is on your own network. The app can't enter a password for a reverse proxy, but works over a VPN.

### Build the image

On x86_64 Linux:

```bash
nix build github:jamiebrynes7/celadon#image
docker load < result
```

Then run the example above with `celadon:dev` in place of the last line.

## Licence

Celadon's code and drawings are under the [MIT licence](LICENSE). The licence does **not** cover the card data (`cards.json`) and the foil masks, in this repository and in the image, because they derive from others' work. [NOTICE.md](NOTICE.md) has the details.
