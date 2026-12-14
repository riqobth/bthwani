// Qualified candidate development migration entry point. No down/reset operation.
package main

import (
	"context"
	"database/sql"
	"fmt"
	"os"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	_ "github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
	"github.com/pressly/goose/v3/lock"
)

type boundedLocker struct{ lock.SessionLocker }

func (l boundedLocker) SessionUnlock(ctx context.Context, conn *sql.Conn) error {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	return l.SessionLocker.SessionUnlock(ctx, conn)
}

func run() error {
	if len(os.Args) != 3 && len(os.Args) != 4 {
		return fmt.Errorf("usage: locked-migrate <migration-directory> up [target]")
	}
	if os.Args[2] != "up" {
		return fmt.Errorf("only forward migration supported")
	}
	dsn := os.Getenv("BTHWANI_MIGRATION_DSN")
	if dsn == "" {
		return fmt.Errorf("missing explicit synthetic migration DSN")
	}
	cfg, err := pgx.ParseConfig(dsn)
	if err != nil || cfg.Host != "127.0.0.1" || cfg.Database != "stores" || cfg.Port == 5432 || cfg.Port == 0 || len(cfg.Fallbacks) != 0 {
		return fmt.Errorf("requires isolated loopback stores fixture")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := sql.Open("pgx", dsn)
	if err != nil {
		return fmt.Errorf("open isolated database failed")
	}
	defer db.Close()
	db.SetMaxOpenConns(1)
	locker, err := lock.NewPostgresSessionLocker(lock.WithLockTimeout(1, 30), lock.WithUnlockTimeout(1, 3))
	if err != nil {
		return err
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, db, os.DirFS(os.Args[1]), goose.WithSessionLocker(boundedLocker{locker}), goose.WithDisableGlobalRegistry(true))
	if err != nil {
		return fmt.Errorf("create migration provider failed: %w", err)
	}
	defer provider.Close()
	var result []*goose.MigrationResult
	if len(os.Args) == 4 {
		version, err := strconv.ParseInt(os.Args[3], 10, 64)
		if err != nil || version <= 0 {
			return fmt.Errorf("invalid target version")
		}
		result, err = provider.UpTo(ctx, version)
		if err != nil {
			return err
		}
	} else {
		result, err = provider.Up(ctx)
		if err != nil {
			return err
		}
	}
	fmt.Printf("MIGRATION_APPLIED_COUNT %d\n", len(result))
	return nil
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "migration failed:", err)
		os.Exit(1)
	}
}
