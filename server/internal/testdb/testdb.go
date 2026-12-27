// Package testdb gives tests a throwaway PostgreSQL database.
// It needs CEPHAL_TEST_DATABASE_URL, a URL of a server where the user may
// create databases (e.g. postgres://postgres:test@127.0.0.1:35433/postgres).
// Without it the tests are skipped.
package testdb

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"net/url"
	"os"
	"testing"

	_ "github.com/jackc/pgx/v5/stdlib"
)

// New creates an empty database and returns its URL; it is dropped at the end.
func New(t testing.TB) string {
	t.Helper()
	admin := os.Getenv("CEPHAL_TEST_DATABASE_URL")
	if admin == "" {
		t.Skip("CEPHAL_TEST_DATABASE_URL is not set")
	}
	db, err := sql.Open("pgx", admin)
	if err != nil {
		t.Fatal(err)
	}
	b := make([]byte, 6)
	rand.Read(b)
	name := "cephal_test_" + hex.EncodeToString(b)
	if _, err := db.Exec(`CREATE DATABASE ` + name); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		db.Exec(`DROP DATABASE IF EXISTS ` + name + ` WITH (FORCE)`)
		db.Close()
	})
	u, err := url.Parse(admin)
	if err != nil {
		t.Fatal(err)
	}
	u.Path = "/" + name
	_ = context.Background()
	return u.String()
}
