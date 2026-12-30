-- name: GetBalance :one
SELECT CAST(coalesce(sum(amount), 0) AS INTEGER) FROM coins;

-- name: GetLastPurchase :one
-- Every purchase has its pack, except those from before there were tickets
-- whose pack became one. All of these were paid with coins.
SELECT CAST(coalesce(max(CAST(source_key AS INTEGER)), 0) AS INTEGER) FROM (
    SELECT packs.source_key FROM packs WHERE packs.source = 'store'
    UNION ALL
    SELECT coins.source_key FROM coins WHERE coins.source = 'pack'
) AS purchases;

-- name: EarnCoins :exec
INSERT INTO coins (source, source_key, amount, created_at) VALUES (?, ?, ?, ?) ON CONFLICT (source, source_key) DO NOTHING;

-- name: SpendCoins :exec
INSERT INTO coins (source, source_key, amount, created_at) VALUES (?, ?, ?, ?);
