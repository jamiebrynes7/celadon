-- name: InsertPack :one
INSERT INTO packs (source, source_key, granted_at, set_id, wrapper_id) VALUES (?, ?, ?, ?, ?) RETURNING *;

-- name: GetPack :one
SELECT * FROM packs WHERE id = ?;

-- name: GetPackBySource :one
SELECT * FROM packs WHERE source = ? AND source_key = ?;

-- name: ListWaitingPacks :many
SELECT * FROM packs WHERE id NOT IN (SELECT pack_id FROM openings) ORDER BY id;
