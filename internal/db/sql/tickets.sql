-- name: CountTickets :one
SELECT CAST(coalesce(sum(amount), 0) AS INTEGER) FROM tickets;

-- name: ListTicketKeys :many
SELECT source_key FROM tickets WHERE source = ? ORDER BY source_key;

-- name: InsertTicket :exec
INSERT INTO tickets (source, source_key, amount, created_at) VALUES (?, ?, ?, ?);
