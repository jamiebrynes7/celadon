# Running a copy

What the people who run a copy of Celadon can rely on. The settings and their defaults are in the [readme](../../README.md#settings).

## Updates

r[server.settings.stable]
Every setting, metric and path in the image of a released version is there in the next one too, and every default is the same.

r[server.update.data]
An update from any released version keeps every pack, card, ticket and coin that the player has.

r[server.update.ids]
Every ID of a set, a card or a wrapper of a released version is there in the next one too.

r[server.settings.invalid]
The server doesn't start with a time zone it doesn't know, a price or a reward below 1, or a public address that isn't https or has a path, a query or a user name.

r[server.settings.apns]
The server doesn't start with only some of the settings for Apple's push service, and names those that are missing. Nor does it start if their key file can't be read or isn't a key from Apple, and then it names the setting, and says nothing of the file's content.

## Images

r[server.images.game-goes-on]
The game can be played while images are missing.

r[server.images.again]
The folder of images can be deleted while the server is stopped. The next start downloads them again.

r[server.images.retry]
Images that couldn't be downloaded are tried again until they are there, with pauses from a minute to 6 hours.

r[server.images.valid]
Only a complete image is kept whose sides are within the expected sizes, and not an error page or a tiny placeholder.

r[server.images.cached]
The address of an image changes when the image does, and browsers are told to keep it for good.

## Metrics

r[server.metrics]
Metrics for Prometheus are at `/metrics`.

r[server.metrics.since-start]
Every metric whose name ends in `_total` counts from the server's start.

r[server.metrics.packs]
`celadon_packs_drawn_total` counts the packs that were opened.

r[server.metrics.images.ready]
`celadon_images_ready` is how many images the server has, each size of a card counted by itself.

r[server.metrics.images.missing]
`celadon_images_missing` is how many images it still has to get, counted the same way. It is above 0 for as long as any is missing.

r[server.metrics.images.failures]
`celadon_image_failures_total` counts each failed attempt to download and convert a picture, once for all of its sizes.

r[server.metrics.todoist.last-success]
`celadon_todoist_last_sync_success_timestamp_seconds` is when a read of Todoist last worked, or the server's start if none has. It is left out without a token.

r[server.metrics.todoist.failures]
`celadon_todoist_sync_failures_total` counts the failed reads of Todoist. It is left out without a token.

r[server.metrics.notifications.sent]
`celadon_notifications_sent_total` counts each message and each test that the push service took, per device.

r[server.metrics.notifications.failures]
`celadon_notification_failures_total` counts each failed attempt to send a message or a test to a device. A device that is gone doesn't count.

r[server.metrics.notifications.dropped]
`celadon_notifications_dropped_total` counts, per device, each message and each test that was given up on because the push service refused it or couldn't be reached. A device that is gone doesn't count.
