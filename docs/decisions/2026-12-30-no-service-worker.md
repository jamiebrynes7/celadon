---
date: 2026-12-30
---

# Notifications without a service worker

The date is when the game was published. The decision may be older.

## Decision

The web game has no service worker. The server sends notifications as [declarative web push](https://webkit.org/blog/16535/meet-declarative-web-push/), which iOS and Safari show by themselves, and the page subscribes through `window.pushManager`.

## Why

Nothing may hold on to an old version of the game, as a service worker can. The notifications don't need one either.

## Turned down

- **A service worker**, also only for the notifications.
