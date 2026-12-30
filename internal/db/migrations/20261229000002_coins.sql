-- +goose Up
-- +goose StatementBegin
-- Coins earned and spent. The balance is the sum of the amounts.
-- A bought pack is also in packs, with the source 'coins' and the same source_key.
CREATE TABLE coins (
    id         INTEGER PRIMARY KEY,
    source     TEXT NOT NULL,     -- 'todoist' for a task, 'pack' for a pack you bought, 'duplicate' for a card you had
    source_key TEXT NOT NULL,     -- Todoist's id of the completion, the number of the purchase, or the pack's id and the card's position, such as '12:4'
    amount     INTEGER NOT NULL,  -- 12 for a task, -60 for a pack, 1 or more for a duplicate
    created_at INTEGER NOT NULL,  -- when the task was completed, the pack bought, or the duplicate's pack finished
    UNIQUE (source, source_key)   -- so nothing is paid or charged twice
);

-- A single row, made at the first connection.
CREATE TABLE todoist_sync (
    id             INTEGER PRIMARY KEY CHECK (id = 1),
    started_at     INTEGER NOT NULL,  -- completions from before this don't count
    last_synced_at INTEGER            -- the last read that worked
);
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DROP TABLE todoist_sync;
DROP TABLE coins;
-- +goose StatementEnd
