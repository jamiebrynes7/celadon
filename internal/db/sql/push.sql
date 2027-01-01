-- name: InsertPushKey :exec
INSERT INTO push_key (id, public_key, private_key) VALUES (1, ?, ?);

-- name: GetPushKey :one
SELECT public_key, private_key FROM push_key;

-- name: SaveSubscription :exec
INSERT INTO push_subscriptions (endpoint, p256dh, auth, created_at) VALUES (?, ?, ?, ?)
ON CONFLICT (endpoint) DO UPDATE SET p256dh = excluded.p256dh, auth = excluded.auth;

-- name: ListSubscriptions :many
SELECT * FROM push_subscriptions ORDER BY created_at, endpoint;

-- name: GetSubscription :one
SELECT * FROM push_subscriptions WHERE endpoint = ?;

-- name: DeleteSubscription :exec
DELETE FROM push_subscriptions WHERE endpoint = ?;

-- name: SaveAppDevice :exec
INSERT INTO app_devices (token, environment, created_at) VALUES (?, ?, ?)
ON CONFLICT (token) DO UPDATE SET environment = excluded.environment;

-- name: ListAppDevices :many
SELECT * FROM app_devices ORDER BY created_at, token;

-- name: GetAppDevice :one
SELECT * FROM app_devices WHERE token = ?;

-- name: DeleteAppDevice :exec
DELETE FROM app_devices WHERE token = ?;
