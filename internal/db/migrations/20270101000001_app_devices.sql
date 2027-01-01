-- +goose Up
-- +goose StatementBegin
-- The iPhones whose app wants notifications.
CREATE TABLE app_devices (
    token       TEXT PRIMARY KEY,  -- Apple's name for the app on that phone, in lower-case hex, which is secret
    environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production')),
    created_at  INTEGER NOT NULL
);
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DROP TABLE app_devices;
-- +goose StatementEnd
