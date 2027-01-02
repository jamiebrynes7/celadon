package game

import (
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"testing"
	"time"

	"github.com/pressly/goose/v3"
)

// beforeTheStore is the last migration from when a day brought a pack.
const beforeTheStore = 20261229000002

// The game as it was on the evening of 29 December 2026.
const oldGame = `
INSERT INTO packs (id, source, source_key, granted_at) VALUES
	(1, 'daily', '2026-12-24', 1000), -- opened
	(2, 'daily', '2026-12-25', 2000), -- opened, with duplicates
	(3, 'daily', '2026-12-26', 3000), -- half-open
	(4, 'coins', '1', 3500),          -- opened
	(5, 'daily', '2026-12-27', 4000), -- waiting
	(6, 'coins', '2', 4500),          -- waiting
	(7, 'daily', '2026-12-28', 5000), -- waiting
	(8, 'coins', '3', 5500),          -- half-open, no card seen
	(9, 'daily', '2026-12-29', 6000); -- waiting
INSERT INTO openings (pack_id, set_id, wrapper_id, opened_at, seen, finished_at) VALUES
	(1, 'base1', 'charizard', 1100, 11, 1200),
	(2, 'base1', 'blastoise', 2100, 11, 2200),
	(3, 'base1', 'venusaur', 3100, 4, NULL),
	(4, 'base1', 'charizard', 3600, 11, 3700),
	(8, 'base1', 'blastoise', 5600, 0, NULL);
INSERT INTO opening_cards (pack_id, position, card_id, is_new) VALUES
	(1, 0, 'base1-4', 1), (1, 1, 'base1-58', 1),
	(2, 0, 'base1-4', 0), (2, 1, 'base1-58', 0), (2, 2, 'base1-2', 1),
	(3, 0, 'base1-44', 1), (3, 1, 'base1-4', 0),
	(4, 0, 'base1-15', 1), (4, 1, 'base1-44', 0),
	(8, 0, 'base1-1', 1);
INSERT INTO coins (source, source_key, amount, created_at) VALUES
	('todoist', 'a', 250, 900), ('pack', '1', -60, 3500), ('pack', '2', -60, 4500), ('pack', '3', -60, 5500),
	('duplicate', '2:0', 15, 2200), ('duplicate', '2:1', 1, 2200), ('duplicate', '4:1', 1, 3700);
INSERT INTO todoist_sync (id, started_at, last_synced_at) VALUES (1, 800, 5900);`

// rows reads everything a query returns, as text.
func rows(t *testing.T, path, query string) []string {
	t.Helper()
	file, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = file.Close() }()
	found, err := file.QueryContext(t.Context(), query)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = found.Close() }()
	columns, err := found.Columns()
	if err != nil {
		t.Fatal(err)
	}
	var all []string
	for found.Next() {
		values, into := make([]any, len(columns)), make([]any, len(columns))
		for i := range values {
			into[i] = &values[i]
		}
		if err := found.Scan(into...); err != nil {
			t.Fatal(err)
		}
		all = append(all, fmt.Sprint(values...))
	}
	if err := found.Err(); err != nil {
		t.Fatal(err)
	}
	return all
}

// updateGame makes a database with the schema from before the store, fills it,
// and starts today's game on it.
func updateGame(t *testing.T, at, contents string) (f *fixture, before func(query string) []string) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "celadon.db")
	file, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	goose.SetBaseFS(os.DirFS("../db"))
	goose.SetLogger(goose.NopLogger())
	if err := goose.SetDialect("sqlite3"); err != nil {
		t.Fatal(err)
	}
	if err := goose.UpToContext(t.Context(), file, "migrations", beforeTheStore); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}
	execIn(t, path, contents)
	old := filepath.Join(t.TempDir(), "old.db")
	execIn(t, path, "VACUUM INTO '"+old+"'")

	london, err := time.LoadLocation("Europe/London")
	if err != nil {
		t.Fatal(err)
	}
	f = &fixture{t: t, path: path, london: london, coinsPerTask: 12, packPrice: 60}
	f.at(at)
	f.start()
	t.Cleanup(func() { _ = f.db.Close() })
	return f, func(query string) []string { t.Helper(); return rows(t, old, query) }
}

func TestTheUpdateKeepsWhatWasOpened(t *testing.T) {
	f, before := updateGame(t, "2026-12-29 18:00:00", oldGame)
	for name, q := range map[string]struct{ old, new string }{
		"cards": {"SELECT * FROM opening_cards ORDER BY 1, 2", "SELECT * FROM opening_cards ORDER BY 1, 2"},
		"coins": {"SELECT * FROM coins ORDER BY id", "SELECT * FROM coins ORDER BY id"},
		"sync":  {"SELECT * FROM todoist_sync", "SELECT * FROM todoist_sync"},
		"openings": {
			"SELECT pack_id, set_id, wrapper_id, opened_at, seen, finished_at, granted_at FROM openings JOIN packs ON id = pack_id ORDER BY 1",
			"SELECT pack_id, set_id, wrapper_id, opened_at, seen, finished_at, granted_at FROM openings JOIN packs ON id = pack_id ORDER BY 1",
		},
	} {
		if want, got := before(q.old), rows(t, f.path, q.new); len(want) == 0 || !reflect.DeepEqual(got, want) {
			t.Errorf("the %s are\n%v, were\n%v", name, got, want)
		}
	}
	if broken := rows(t, f.path, "PRAGMA foreign_key_check"); broken != nil {
		t.Errorf("broken references: %v", broken)
	}
	if left := rows(t, f.path, "SELECT name FROM sqlite_master WHERE instr(name || sql, 'new_') > 0"); left != nil {
		t.Errorf("left over: %v", left)
	}

	home := f.home()
	if len(home.HalfOpen) != 2 || home.HalfOpen[0].PackID != 3 || home.HalfOpen[0].Seen != 4 || home.HalfOpen[0].Wrapper.ID != "venusaur" || home.HalfOpen[1].PackID != 8 {
		t.Errorf("half-open are %+v", home.HalfOpen)
	}
	// Carrying on pays for the duplicate, and paying for old ones finds none.
	f.payOld()
	f.wantCoins(87)
	f.finish(home.HalfOpen[0])
	f.wantCoins(102)
}

func TestTheUpdateTurnsWaitingPacksIntoTickets(t *testing.T) {
	f, _ := updateGame(t, "2026-12-29 18:00:00", oldGame)
	want := []string{
		"daily 2026-12-24 1 1000", "daily 2026-12-25 1 2000", "daily 2026-12-26 1 3000", "daily 2026-12-27 1 4000", "daily 2026-12-28 1 5000", "daily 2026-12-29 1 6000",
		"opened 2026-12-24 -1 1100", "opened 2026-12-25 -1 2100", "opened 2026-12-26 -1 3100",
		"returned 2 1 4500",
	}
	const tickets = "SELECT source || ' ' || source_key || ' ' || amount || ' ' || created_at FROM tickets ORDER BY id"
	if got := rows(t, f.path, tickets); !reflect.DeepEqual(got, want) {
		t.Errorf("the tickets are\n%v, want\n%v", got, want)
	}
	// Three daily packs and a bought one waited.
	f.wantTickets(4)
	f.wantWaiting(0)
	f.restart()
	f.wantTickets(4)
}

// r[verify store.purchase.taken-by-ticket]
func TestTheGameGoesOnAfterTheUpdate(t *testing.T) {
	f, _ := updateGame(t, "2026-12-29 18:00:00", oldGame)
	f.wantNext(4)
	// The number of the pack that became a ticket is used up.
	if _, err := f.TakePack(t.Context(), 2, "base1", WithCoins); !errors.Is(err, ErrTaken) {
		t.Errorf("purchase 2 can be made again: %v", err)
	}
	if again := f.buy(1, WithCoins); again.ID != 4 {
		t.Errorf("purchase 1 took pack %d, was 4", again.ID)
	}
	f.wantCoins(87)

	f.buy(4, WithCoins)
	p := f.buy(5, WithTicket)
	f.wantCoins(27)
	f.wantTickets(3)
	f.wantWaiting(2)
	if o := f.open(p.ID); o.PackID != p.ID || len(o.Cards) != 11 {
		t.Errorf("opened %+v", o)
	}

	f.at("2026-12-30 04:59:59")
	f.wantTickets(3)
	f.at("2026-12-30 05:00:00")
	f.wantTickets(4)
	f.at("2027-01-01 09:00:00")
	f.wantTickets(6)
}

func TestTheUpdateMakesUpForMissedDays(t *testing.T) {
	f, _ := updateGame(t, "2026-12-31 08:00:00", oldGame)
	f.wantTickets(6)
}

func TestTheUpdateOfAnEmptyGame(t *testing.T) {
	f, _ := updateGame(t, "2026-12-29 18:00:00", "")
	f.wantTickets(1)
	f.wantNext(1)
}
