-- name: ListLanes :many
-- last_purchase is the number of the last purchase from the lane, or 0.
SELECT lanes.set_id, lanes.wrapper_id, CAST(coalesce(
    (SELECT max(CAST(packs.source_key AS INTEGER)) FROM packs WHERE packs.source = 'store' AND packs.set_id = lanes.set_id), 0
) AS INTEGER) AS last_purchase FROM lanes;

-- name: SetLane :exec
INSERT INTO lanes (set_id, wrapper_id) VALUES (?, ?) ON CONFLICT (set_id) DO UPDATE SET wrapper_id = excluded.wrapper_id;
