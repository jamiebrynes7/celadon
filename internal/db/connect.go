package db

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"

	"github.com/pressly/goose/v3"
	"github.com/samber/oops"
	_ "modernc.org/sqlite" // SQLite driver
)

// DB wraps the connection and its queries.
type DB struct {
	*Queries
	conn *sql.DB
}

// Connect opens the SQLite database at path and runs migrations.
func Connect(ctx context.Context, path string) (*DB, error) {
	// One connection keeps the pragmas applied and avoids lock contention.
	conn, err := sql.Open("sqlite", path+"?_pragma=journal_mode(wal)&_pragma=busy_timeout(5000)&_pragma=foreign_keys(1)")
	if err != nil {
		return nil, oops.Wrapf(err, "open database")
	}
	// r[impl store.purchase.simultaneous]
	conn.SetMaxOpenConns(1)

	if err := migrate(ctx, conn); err != nil {
		if closeErr := conn.Close(); closeErr != nil {
			slog.ErrorContext(ctx, "close database after migration error", "error", closeErr)
		}
		return nil, oops.Wrapf(err, "migrate database")
	}

	return &DB{Queries: New(conn), conn: conn}, nil
}

func (db *DB) Close() error {
	return db.conn.Close()
}

// WithTx runs fn in a transaction, committing if it returns nil.
func (db *DB) WithTx(ctx context.Context, fn func(*Queries) error) error {
	tx, err := db.conn.BeginTx(ctx, nil)
	if err != nil {
		return oops.Wrapf(err, "begin transaction")
	}
	defer func() {
		if rollbackErr := tx.Rollback(); rollbackErr != nil && !errors.Is(rollbackErr, sql.ErrTxDone) {
			slog.ErrorContext(ctx, "rollback transaction", "error", rollbackErr)
		}
	}()

	if err := fn(db.Queries.WithTx(tx)); err != nil {
		return err
	}
	return oops.Wrapf(tx.Commit(), "commit transaction")
}

type gooseLogger struct{}

func (gooseLogger) Fatalf(format string, v ...any) { slog.Error(fmt.Sprintf(format, v...)) }
func (gooseLogger) Printf(format string, v ...any) { slog.Info(fmt.Sprintf(format, v...)) }

func migrate(ctx context.Context, conn *sql.DB) error {
	goose.SetBaseFS(migrationsFS)
	goose.SetLogger(gooseLogger{})

	if err := goose.SetDialect("sqlite3"); err != nil {
		return oops.Wrapf(err, "set goose dialect")
	}
	return oops.Wrapf(goose.UpContext(ctx, conn, "migrations"), "run migrations")
}
