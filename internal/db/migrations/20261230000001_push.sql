-- +goose Up
-- +goose StatementBegin
-- The key pair that signs notifications, in a single row made at the first
-- start. Every subscription belongs to it, so it must stay the same.
CREATE TABLE push_key (
    id          INTEGER PRIMARY KEY CHECK (id = 1),
    public_key  TEXT NOT NULL,
    private_key TEXT NOT NULL
);

-- The devices that want notifications.
CREATE TABLE push_subscriptions (
    endpoint   TEXT PRIMARY KEY,  -- the address at the push service, which is secret
    p256dh     TEXT NOT NULL,     -- the browser's keys, in base64url
    auth       TEXT NOT NULL,
    created_at INTEGER NOT NULL
);
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DROP TABLE push_subscriptions;
DROP TABLE push_key;
-- +goose StatementEnd
