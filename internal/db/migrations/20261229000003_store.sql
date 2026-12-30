-- +goose Up
-- +goose StatementBegin
-- Tickets given and used. The same shape as coins: the number of tickets is the sum.
CREATE TABLE tickets (
    id         INTEGER PRIMARY KEY,
    source     TEXT NOT NULL,     -- 'daily' for a day, 'pack' for a pack you took. From before there were tickets: 'opened' for a day whose pack was opened, 'returned' for a bought pack that wasn't
    source_key TEXT NOT NULL,     -- the date, or the number of the purchase
    amount     INTEGER NOT NULL,  -- 1 for a day, -1 for a pack
    created_at INTEGER NOT NULL,
    UNIQUE (source, source_key)   -- so a day never gives two
);

-- The pack in front of each set's lane in the store.
CREATE TABLE lanes (
    set_id     TEXT PRIMARY KEY,
    wrapper_id TEXT NOT NULL
);

-- Every day that brought a pack brought a ticket. It is used if the pack was opened.
INSERT INTO tickets (source, source_key, amount, created_at)
SELECT 'daily', source_key, 1, granted_at FROM packs WHERE source = 'daily' ORDER BY source_key;

INSERT INTO tickets (source, source_key, amount, created_at)
SELECT 'opened', packs.source_key, -1, openings.opened_at
FROM packs JOIN openings ON openings.pack_id = packs.id WHERE packs.source = 'daily' ORDER BY packs.source_key;

-- A bought pack that wasn't opened becomes a ticket. Its coins stay spent.
INSERT INTO tickets (source, source_key, amount, created_at)
SELECT 'returned', source_key, 1, granted_at
FROM packs WHERE source = 'coins' AND id NOT IN (SELECT pack_id FROM openings) ORDER BY id;

-- Only opened packs are left, and those know their set and wrapper. The three
-- tables are made anew, because SQLite can't add a column that must have a value.
CREATE TABLE new_packs (
    id         INTEGER PRIMARY KEY,
    source     TEXT NOT NULL,      -- 'store' for one you took off its peg, 'daily' for one from before there were tickets
    source_key TEXT NOT NULL,      -- the number of the purchase, or the date
    granted_at INTEGER NOT NULL,
    set_id     TEXT NOT NULL,
    wrapper_id TEXT NOT NULL,
    UNIQUE (source, source_key)    -- so the same purchase never gives two
);

CREATE TABLE new_openings (
    pack_id     INTEGER PRIMARY KEY REFERENCES new_packs (id),
    opened_at   INTEGER NOT NULL,
    seen        INTEGER NOT NULL DEFAULT 0,  -- how many cards were turned over, only ever grows
    finished_at INTEGER            -- empty until the summary is reached
);

CREATE TABLE new_opening_cards (
    pack_id    INTEGER NOT NULL REFERENCES new_openings (pack_id),
    position   INTEGER NOT NULL,   -- from 0
    card_id    TEXT NOT NULL,      -- such as 'base1-4'
    is_new     INTEGER NOT NULL,   -- 1 if you didn't have it before this pack
    PRIMARY KEY (pack_id, position)
);

INSERT INTO new_packs (id, source, source_key, granted_at, set_id, wrapper_id)
SELECT packs.id, CASE packs.source WHEN 'coins' THEN 'store' ELSE packs.source END, packs.source_key, packs.granted_at, openings.set_id, openings.wrapper_id
FROM packs JOIN openings ON openings.pack_id = packs.id;

INSERT INTO new_openings (pack_id, opened_at, seen, finished_at)
SELECT pack_id, opened_at, seen, finished_at FROM openings;

INSERT INTO new_opening_cards (pack_id, position, card_id, is_new)
SELECT pack_id, position, card_id, is_new FROM opening_cards;

DROP TABLE opening_cards;
DROP TABLE openings;
DROP TABLE packs;
ALTER TABLE new_packs RENAME TO packs;
ALTER TABLE new_openings RENAME TO openings;
ALTER TABLE new_opening_cards RENAME TO opening_cards;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
-- Which packs were waiting is gone, so going back takes a backup. This fails on purpose.
SELECT * FROM the_store_migration_cannot_be_undone;
-- +goose StatementEnd
