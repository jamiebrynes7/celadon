-- name: GetOpening :one
SELECT sqlc.embed(openings), sqlc.embed(packs) FROM openings JOIN packs ON packs.id = openings.pack_id WHERE openings.pack_id = ?;

-- name: ListUnfinishedOpenings :many
SELECT sqlc.embed(openings), sqlc.embed(packs) FROM openings JOIN packs ON packs.id = openings.pack_id
WHERE openings.finished_at IS NULL ORDER BY openings.opened_at, openings.pack_id;

-- name: ListOpeningCards :many
SELECT cards.position, cards.card_id, cards.is_new, coins.amount AS paid
FROM opening_cards AS cards
LEFT JOIN coins ON coins.source = 'duplicate' AND coins.source_key = cards.pack_id || ':' || cards.position
WHERE cards.pack_id = ? ORDER BY cards.position;

-- name: ListUnpaidDuplicates :many
SELECT cards.pack_id, cards.position, cards.card_id, packs.set_id, openings.finished_at
FROM opening_cards AS cards JOIN openings ON openings.pack_id = cards.pack_id JOIN packs ON packs.id = cards.pack_id
WHERE openings.finished_at IS NOT NULL AND cards.is_new = 0 AND NOT EXISTS (
    SELECT 1 FROM coins WHERE coins.source = 'duplicate' AND coins.source_key = cards.pack_id || ':' || cards.position
)
ORDER BY cards.pack_id, cards.position;

-- name: PayDuplicate :exec
INSERT INTO coins (source, source_key, amount, created_at)
VALUES ('duplicate', CAST(sqlc.arg(pack_id) AS INTEGER) || ':' || CAST(sqlc.arg(position) AS INTEGER), sqlc.arg(amount), sqlc.arg(created_at));

-- name: ListOwnedCards :many
SELECT DISTINCT card_id FROM opening_cards;

-- name: InsertOpening :exec
INSERT INTO openings (pack_id, opened_at) VALUES (?, ?);

-- name: InsertOpeningCard :exec
INSERT INTO opening_cards (pack_id, position, card_id, is_new) VALUES (?, ?, ?, ?);

-- name: RaiseSeen :exec
UPDATE openings SET seen = sqlc.arg(seen) WHERE pack_id = sqlc.arg(pack_id) AND seen < sqlc.arg(seen);

-- name: FinishOpening :exec
UPDATE openings SET finished_at = ? WHERE pack_id = ? AND finished_at IS NULL;

-- name: ListSeenCards :many
-- The cards that were turned over. Those of a finished pack count, also if they were skipped.
SELECT cards.card_id, CAST(max(openings.finished_at IS NOT NULL) AS INTEGER) AS is_finished
FROM opening_cards AS cards JOIN openings ON openings.pack_id = cards.pack_id
WHERE openings.finished_at IS NOT NULL OR cards.position < openings.seen
GROUP BY cards.card_id;

-- name: ListVisibleCards :many
-- The cards that were turned over, or whose pack is finished, the pack that was
-- opened first first. is_last_finished says that the card is from the pack that was finished last.
SELECT cards.card_id, packs.set_id, openings.opened_at, CAST(openings.pack_id IS (
    SELECT last.pack_id FROM openings AS last WHERE last.finished_at IS NOT NULL ORDER BY last.finished_at DESC, last.pack_id DESC LIMIT 1
) AS INTEGER) AS is_last_finished
FROM opening_cards AS cards JOIN openings ON openings.pack_id = cards.pack_id JOIN packs ON packs.id = cards.pack_id
WHERE openings.finished_at IS NOT NULL OR cards.position < openings.seen
ORDER BY openings.opened_at, openings.pack_id, cards.position;

-- name: ListLastOpenedCards :many
-- The cards of the packs that were opened last, turned over or not.
SELECT cards.pack_id, packs.set_id, cards.card_id
FROM opening_cards AS cards JOIN packs ON packs.id = cards.pack_id
WHERE cards.pack_id IN (SELECT openings.pack_id FROM openings ORDER BY openings.opened_at DESC, openings.pack_id DESC LIMIT sqlc.arg(packs));
