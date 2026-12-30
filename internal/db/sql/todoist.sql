-- name: GetTodoistSync :one
SELECT * FROM todoist_sync;

-- name: SaveTodoistSync :one
INSERT INTO todoist_sync (id, started_at, last_synced_at) VALUES (1, sqlc.arg(read_at), sqlc.arg(read_at))
ON CONFLICT (id) DO UPDATE SET last_synced_at = excluded.last_synced_at
RETURNING started_at;
