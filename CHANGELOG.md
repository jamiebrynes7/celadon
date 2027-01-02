# Changelog

What each version of Celadon brings, for the people who run or play a copy.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed

- Celadon's repository now checks that the store's rules in `docs` are linked to current code and tests. Nothing changes for players or in the image.

## [0.2.0] - 2027-01-01

### Added

- An iPhone app that opens your packs in 3D. You build it yourself, as the readme says.
- The iPhone app has the table with your packs, as in the web game. Drag one onto the Poké Ball to open it.
- The iPhone app has the store. Take packs off the wall with a ticket or with coins, and see new sets arrive.
- The iPhone app has your collection. Take a binder off the shelf, turn its pages with a finger and hold up a card.
- The iPhone app has settings. Switch the tilt off, see how the Todoist sync is going, and use another server.
- The iPhone app says when it stops opening, at most a year after you built it, and can remind you two weeks before. `just ios-phone` renews it once less than 60 days are left.
- The iPhone app gets notifications about new tickets, and when you have the coins for another pack. Switch them on in its settings. Your server needs a key from Apple for them, as the readme says.
- New settings for notifications in the iPhone app: `CELADON_APNS_KEY_FILE`, `CELADON_APNS_KEY_ID`, `CELADON_APNS_TEAM_ID` and `CELADON_APNS_APP_ID`. Without them nothing changes.
- The iPhone app now slides smoothly from one tab to another.

### Changed

- After 9 packs in a row without a holo, the next one now has one for certain. Packs you opened before this update count too.
- This update changes the database. Going back to an older version takes a backup from before it.
- Celadon's repository now has a demo for developers. Nothing changes for players or in the image.
- Celadon's repository now says in `docs` what the game promises. Nothing changes for players or in the image.

## [0.1.0] - 2026-12-30

The first public version.

### Added

- Open booster packs of Base Set, Jungle and Fossil in 3D, and collect their cards in binders. Each set unlocks the next.
- Get a ticket for a pack every day, and earn coins for more with duplicate cards and, if you connect it, completed Todoist tasks.
- Get notifications on Apple devices about new tickets, and when you have the coins for another pack.
- Run your own copy from a container image for x86_64 Linux, with metrics for Prometheus.

[unreleased]: https://github.com/jamiebrynes7/celadon/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/jamiebrynes7/celadon/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/jamiebrynes7/celadon/releases/tag/v0.1.0
