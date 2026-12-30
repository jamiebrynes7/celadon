-- +goose Up
-- +goose StatementBegin
-- Times are Unix seconds.

-- One row per pack you have been given. It is waiting until an opening uses it.
CREATE TABLE packs (
    id         INTEGER PRIMARY KEY,
    source     TEXT NOT NULL,      -- 'daily'
    source_key TEXT NOT NULL,      -- for a daily pack its date, such as '2026-12-29'
    granted_at INTEGER NOT NULL,
    UNIQUE (source, source_key)    -- so the same day never gives two
);

-- One row per pack you have opened.
CREATE TABLE openings (
    pack_id     INTEGER PRIMARY KEY REFERENCES packs (id),
    set_id      TEXT NOT NULL,
    wrapper_id  TEXT NOT NULL,
    opened_at   INTEGER NOT NULL,
    seen        INTEGER NOT NULL DEFAULT 0,  -- how many cards were turned over, only ever grows
    finished_at INTEGER            -- empty until the summary is reached
);

-- Its 11 cards, in the order they come out.
CREATE TABLE opening_cards (
    pack_id    INTEGER NOT NULL REFERENCES openings (pack_id),
    position   INTEGER NOT NULL,   -- from 0
    card_id    TEXT NOT NULL,      -- such as 'base1-4'
    is_new     INTEGER NOT NULL,   -- 1 if you didn't have it before this pack
    PRIMARY KEY (pack_id, position)
);
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DROP TABLE opening_cards;
DROP TABLE openings;
DROP TABLE packs;
-- +goose StatementEnd
