---
name: write-changelog
description: Use when a pull request changes something for the people who run or play a copy, which takes an entry in CHANGELOG.md, or when preparing a release or pushing a version tag. Says how entries are written for the people who run or play a copy, and how a release goes.
---

# Changelog

`CHANGELOG.md` follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Its readers run or play a copy of Celadon and want to know what an update brings.

## Entries

- **Say what the player can now do**, or what is better for them, not how it was built.
- **Keep it short**: one line each, without subpoints. A pull request usually needs one entry, not one per commit.
- **Leave out technical detail**, such as packages, queries, components and refactorings.
- **Say what matters to people who run a copy**, even if players don't notice it:
  - the update changes the database so that going back takes a backup
  - a setting or metric is new or renamed, or a default is different. Give its full name
- **A change that they don't notice** gets no entry, such as one to tests, CI, documents or skills.

Add entries under `## [Unreleased]`, in one of these categories. Keep them in this order, and add the heading if it isn't there yet:

- `### Added` for what is new
- `### Changed` for what works differently
- `### Deprecated` for what will be removed
- `### Removed` for what is gone
- `### Fixed` for what was broken
- `### Security` for closed holes

Good:

- "Take a pack from the store with a ticket or with coins."
- "The ball no longer stays shut when a pack can't be opened."
- "This update changes the database. Going back to an older version takes a backup from before it."
- "New setting `CELADON_PACK_PRICE`: what a pack costs in coins."

Bad:

- "Added a `lanes` table and moved the purchase into one transaction"
- "Fixed `Catch` not resolving when `PUT /opening` fails"
- "Database migration" (doesn't say what it means for going back)
- "Various improvements"

## Release

Only when the user asks for one, and with the version they name:

1. Open a pull request that moves the entries of `Unreleased` under a new heading `## [1.2.3] - YYYY-MM-DD`, with the day of the release. `## [Unreleased]` stays on top, empty. The entries it moves are its own, so it adds no other.
2. In it, update the links at the bottom: `[unreleased]` compares the new tag with `HEAD`, and `[1.2.3]` compares the tag before it with the new one.
3. After it is merged, and only when the user asks, push the tag `v1.2.3` on that commit of `master`. This publishes the image.
