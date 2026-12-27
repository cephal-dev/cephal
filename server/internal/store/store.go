// Package store holds the server's PostgreSQL database: workspaces, devices, invites,
// the log of entries and the index of blobs (docs/SERVER_DESIGN.md §4).
package store

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
)

var (
	ErrNotFound      = errors.New("not found")
	ErrInvalidInvite = errors.New("invalid invite")
	ErrQuota         = errors.New("quota exceeded")
	ErrBadCovers     = errors.New("covers is above the head")
)

// Store is the PostgreSQL implementation. Writers of one workspace are
// serialised by a row lock on its `workspace` row (SELECT ... FOR UPDATE), not
// by a process-wide lock, so a second server process could share the database.
type Store struct {
	db  *sql.DB
	now func() time.Time

	watch sync.Map // workspace id -> *hub (wake-ups stay in this process)
}

type Workspace struct {
	ID         string
	Name       string
	CreatedAt  int64
	HeadSeq    int64
	QuotaBytes int64
}

type WorkspaceStats struct {
	Workspace
	Entries    int64
	EntryBytes int64
	Blobs      int64
	BlobBytes  int64
	Devices    int64
}

type Device struct {
	ID          string `json:"id"`
	WorkspaceID string `json:"-"`
	Name        string `json:"name"`
	Platform    string `json:"platform"`
	ClientID    string `json:"client_id"`
	CreatedAt   int64  `json:"created_at"`
	LastSeenAt  int64  `json:"last_seen_at"`
	AckedSeq    int64  `json:"acked_seq"`
	LastIP      string `json:"-"`
	Current     bool   `json:"current"`
}

type Entry struct {
	Seq       int64
	EntryID   string
	DeviceID  string
	Kind      string
	CoversSeq int64
	CreatedAt int64
	Size      int64
	Data      []byte
}

type Blob struct {
	Hash      string
	Size      int64
	CreatedAt int64
}

// Open connects to PostgreSQL (a URL like postgres://user:pass@host/db) and
// migrates the schema.
func Open(ctx context.Context, dsn string) (*Store, error) {
	db, err := sql.Open("pgx", dsn)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(20)
	db.SetConnMaxLifetime(30 * time.Minute)
	pctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	if err := db.PingContext(pctx); err != nil {
		db.Close()
		return nil, fmt.Errorf("cannot reach the database: %w", err)
	}
	s := &Store{db: db, now: time.Now}
	if err := s.migrate(ctx); err != nil {
		db.Close()
		return nil, err
	}
	return s, nil
}

func (s *Store) Close() error { return s.db.Close() }

func (s *Store) millis() int64 { return s.now().UnixMilli() }

// migrations are numbered and additive; each one is a list of statements.
var migrations = [][]string{
	{
		`CREATE TABLE workspace (
		  id TEXT PRIMARY KEY, name TEXT NOT NULL, created_at BIGINT NOT NULL,
		  head_seq BIGINT NOT NULL DEFAULT 0, quota_bytes BIGINT NOT NULL DEFAULT 0)`,
		`CREATE TABLE device (
		  id TEXT PRIMARY KEY,
		  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
		  name TEXT NOT NULL, platform TEXT NOT NULL, client_id TEXT NOT NULL,
		  token_hash BYTEA NOT NULL UNIQUE, created_at BIGINT NOT NULL,
		  last_seen_at BIGINT, last_ip TEXT, acked_seq BIGINT NOT NULL DEFAULT 0)`,
		`CREATE INDEX device_workspace ON device(workspace_id)`,
		`CREATE TABLE invite (
		  code_hash BYTEA PRIMARY KEY,
		  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
		  created_by TEXT, expires_at BIGINT NOT NULL)`,
		`CREATE TABLE entry (
		  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
		  seq BIGINT NOT NULL, entry_id TEXT NOT NULL, device_id TEXT NOT NULL,
		  kind TEXT NOT NULL, covers_seq BIGINT NOT NULL DEFAULT 0,
		  created_at BIGINT NOT NULL, size BIGINT NOT NULL, data BYTEA NOT NULL,
		  PRIMARY KEY (workspace_id, seq), UNIQUE (workspace_id, entry_id))`,
		`CREATE TABLE blob (
		  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
		  hash TEXT NOT NULL, size BIGINT NOT NULL, created_at BIGINT NOT NULL,
		  PRIMARY KEY (workspace_id, hash))`,
		`CREATE TABLE upload (
		  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
		  hash TEXT NOT NULL, length BIGINT NOT NULL,
		  created_at BIGINT NOT NULL, updated_at BIGINT NOT NULL,
		  PRIMARY KEY (workspace_id, hash))`,
	},
}

func (s *Store) migrate(ctx context.Context) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	// One server at a time migrates.
	if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(7243001)`); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)`); err != nil {
		return err
	}
	var v int
	var raw string
	err = tx.QueryRowContext(ctx, `SELECT value FROM meta WHERE key='schema_version'`).Scan(&raw)
	if err == nil {
		fmt.Sscan(raw, &v)
	} else if !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	if v > len(migrations) {
		return fmt.Errorf("database schema %d is newer than this server (%d)", v, len(migrations))
	}
	for i := v; i < len(migrations); i++ {
		for _, st := range migrations[i] {
			if _, err := tx.ExecContext(ctx, st); err != nil {
				return fmt.Errorf("migration %d: %w", i+1, err)
			}
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO meta(key,value) VALUES('schema_version',$1) ON CONFLICT(key) DO UPDATE SET value=excluded.value`, fmt.Sprint(i+1)); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// ---- random ids and secrets ----

func randomHex(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}

func randomToken(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return base64.RawURLEncoding.EncodeToString(b)
}

func hashSecret(s string) []byte {
	h := sha256.Sum256([]byte(s))
	return h[:]
}

// ---- workspaces ----

func (s *Store) CreateWorkspace(ctx context.Context, name string, quota int64) (Workspace, error) {
	name = strings.TrimSpace(name)
	if name == "" {
		name = "Cephal"
	}
	w := Workspace{ID: randomHex(16), Name: name, CreatedAt: s.millis(), QuotaBytes: quota}
	_, err := s.db.ExecContext(ctx, `INSERT INTO workspace(id,name,created_at,head_seq,quota_bytes) VALUES($1,$2,$3,0,$4)`,
		w.ID, w.Name, w.CreatedAt, w.QuotaBytes)
	return w, err
}

func (s *Store) GetWorkspace(ctx context.Context, id string) (Workspace, error) {
	var w Workspace
	err := s.db.QueryRowContext(ctx, `SELECT id,name,created_at,head_seq,quota_bytes FROM workspace WHERE id=$1`, id).
		Scan(&w.ID, &w.Name, &w.CreatedAt, &w.HeadSeq, &w.QuotaBytes)
	if errors.Is(err, sql.ErrNoRows) {
		return w, ErrNotFound
	}
	return w, err
}

func (s *Store) ListWorkspaces(ctx context.Context) ([]WorkspaceStats, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT id FROM workspace ORDER BY created_at`)
	if err != nil {
		return nil, err
	}
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, err
		}
		ids = append(ids, id)
	}
	rows.Close()
	var out []WorkspaceStats
	for _, id := range ids {
		st, err := s.Stats(ctx, id)
		if err != nil {
			return nil, err
		}
		out = append(out, st)
	}
	return out, nil
}

func (s *Store) Stats(ctx context.Context, id string) (WorkspaceStats, error) {
	w, err := s.GetWorkspace(ctx, id)
	if err != nil {
		return WorkspaceStats{}, err
	}
	st := WorkspaceStats{Workspace: w}
	if err := s.db.QueryRowContext(ctx, `SELECT COUNT(*), COALESCE(SUM(size),0) FROM entry WHERE workspace_id=$1`, id).Scan(&st.Entries, &st.EntryBytes); err != nil {
		return st, err
	}
	if err := s.db.QueryRowContext(ctx, `SELECT COUNT(*), COALESCE(SUM(size),0) FROM blob WHERE workspace_id=$1`, id).Scan(&st.Blobs, &st.BlobBytes); err != nil {
		return st, err
	}
	err = s.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM device WHERE workspace_id=$1`, id).Scan(&st.Devices)
	return st, err
}

func (s *Store) DeleteWorkspace(ctx context.Context, id string) error {
	res, err := s.db.ExecContext(ctx, `DELETE FROM workspace WHERE id=$1`, id)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrNotFound
	}
	return nil
}

// ---- invites and devices ----

// CreateInvite returns a new one-time code for the workspace.
func (s *Store) CreateInvite(ctx context.Context, workspaceID, createdBy string, ttl time.Duration) (code string, expires int64, err error) {
	if _, err := s.GetWorkspace(ctx, workspaceID); err != nil {
		return "", 0, err
	}
	code = randomToken(16)
	expires = s.now().Add(ttl).UnixMilli()
	var by any
	if createdBy != "" {
		by = createdBy
	}
	_, err = s.db.ExecContext(ctx, `INSERT INTO invite(code_hash,workspace_id,created_by,expires_at) VALUES($1,$2,$3,$4)`,
		hashSecret(code), workspaceID, by, expires)
	return code, expires, err
}

type Enrolment struct {
	Workspace Workspace
	DeviceID  string
	Token     string
}

// Enroll consumes an invite and creates the device, in one transaction.
func (s *Store) Enroll(ctx context.Context, code, name, platform, clientID string) (Enrolment, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return Enrolment{}, err
	}
	defer tx.Rollback()
	var wsID string
	var expires int64
	h := hashSecret(code)
	// DELETE ... RETURNING takes the invite atomically: two devices racing
	// with the same code cannot both get it.
	err = tx.QueryRowContext(ctx, `DELETE FROM invite WHERE code_hash=$1 RETURNING workspace_id, expires_at`, h).Scan(&wsID, &expires)
	if errors.Is(err, sql.ErrNoRows) {
		return Enrolment{}, ErrInvalidInvite
	}
	if err != nil {
		return Enrolment{}, err
	}
	if expires < s.millis() {
		tx.Commit() // the expired invite is gone
		return Enrolment{}, ErrInvalidInvite
	}
	token := randomToken(32)
	dev := randomHex(8)
	if _, err := tx.ExecContext(ctx, `INSERT INTO device(id,workspace_id,name,platform,client_id,token_hash,created_at) VALUES($1,$2,$3,$4,$5,$6,$7)`,
		dev, wsID, name, platform, clientID, hashSecret(token), s.millis()); err != nil {
		return Enrolment{}, err
	}
	var w Workspace
	if err := tx.QueryRowContext(ctx, `SELECT id,name,created_at,head_seq,quota_bytes FROM workspace WHERE id=$1`, wsID).
		Scan(&w.ID, &w.Name, &w.CreatedAt, &w.HeadSeq, &w.QuotaBytes); err != nil {
		return Enrolment{}, err
	}
	if err := tx.Commit(); err != nil {
		return Enrolment{}, err
	}
	return Enrolment{Workspace: w, DeviceID: dev, Token: token}, nil
}

// Authenticate finds the device of a token and records that it was seen.
func (s *Store) Authenticate(ctx context.Context, token, ip string) (Device, error) {
	var d Device
	var seen sql.NullInt64
	err := s.db.QueryRowContext(ctx, `SELECT id,workspace_id,name,platform,client_id,created_at,last_seen_at,acked_seq FROM device WHERE token_hash=$1`, hashSecret(token)).
		Scan(&d.ID, &d.WorkspaceID, &d.Name, &d.Platform, &d.ClientID, &d.CreatedAt, &seen, &d.AckedSeq)
	if errors.Is(err, sql.ErrNoRows) {
		return d, ErrNotFound
	}
	if err != nil {
		return d, err
	}
	d.LastSeenAt = seen.Int64
	// Write the last-seen time at most once a minute: a read must not be a write.
	if now := s.millis(); now-d.LastSeenAt > 60_000 {
		s.db.ExecContext(ctx, `UPDATE device SET last_seen_at=$1, last_ip=$2 WHERE id=$3`, now, ip, d.ID)
		d.LastSeenAt = now
	}
	return d, nil
}

func (s *Store) ListDevices(ctx context.Context, workspaceID, current string) ([]Device, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT id,name,platform,client_id,created_at,COALESCE(last_seen_at,0),acked_seq FROM device WHERE workspace_id=$1 ORDER BY created_at`, workspaceID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Device
	for rows.Next() {
		var d Device
		if err := rows.Scan(&d.ID, &d.Name, &d.Platform, &d.ClientID, &d.CreatedAt, &d.LastSeenAt, &d.AckedSeq); err != nil {
			return nil, err
		}
		d.Current = d.ID == current
		out = append(out, d)
	}
	return out, rows.Err()
}

func (s *Store) RenameDevice(ctx context.Context, workspaceID, id, name string) error {
	res, err := s.db.ExecContext(ctx, `UPDATE device SET name=$1 WHERE id=$2 AND workspace_id=$3`, name, id, workspaceID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrNotFound
	}
	return nil
}

// RevokeDevice deletes a device of the workspace (workspaceID "" for the admin command).
func (s *Store) RevokeDevice(ctx context.Context, workspaceID, id string) error {
	q, args := `DELETE FROM device WHERE id=$1`, []any{id}
	if workspaceID != "" {
		q, args = `DELETE FROM device WHERE id=$1 AND workspace_id=$2`, []any{id, workspaceID}
	}
	res, err := s.db.ExecContext(ctx, q, args...)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrNotFound
	}
	return nil
}

// AllDevices lists the devices of a workspace for the admin command.
func (s *Store) AllDevices(ctx context.Context, workspaceID string) ([]Device, error) {
	return s.ListDevices(ctx, workspaceID, "")
}

// ---- the log ----

type PushResult struct {
	Seq     int64
	Head    int64
	Created bool
	Removed int64 // entries deleted by a snapshot
}

type PushOptions struct {
	EntryID   string
	DeviceID  string
	Kind      string // "changes" or "snapshot"
	CoversSeq int64
	Data      []byte
}

// Push appends an entry. A second push of the same EntryID returns the first
// result with Created false and stores nothing. A snapshot also deletes every
// entry up to CoversSeq in the same transaction.
func (s *Store) Push(ctx context.Context, workspaceID string, o PushOptions) (PushResult, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return PushResult{}, err
	}
	defer tx.Rollback()

	var head, quota int64
	if err := tx.QueryRowContext(ctx, `SELECT head_seq, quota_bytes FROM workspace WHERE id=$1 FOR UPDATE`, workspaceID).Scan(&head, &quota); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return PushResult{}, ErrNotFound
		}
		return PushResult{}, err
	}
	var prev int64
	err = tx.QueryRowContext(ctx, `SELECT seq FROM entry WHERE workspace_id=$1 AND entry_id=$2`, workspaceID, o.EntryID).Scan(&prev)
	if err == nil {
		return PushResult{Seq: prev, Head: head}, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return PushResult{}, err
	}
	if o.Kind == "snapshot" && (o.CoversSeq > head || o.CoversSeq < 0) {
		return PushResult{}, ErrBadCovers
	}
	if quota > 0 {
		var used int64
		tx.QueryRowContext(ctx, `SELECT COALESCE((SELECT SUM(size) FROM entry WHERE workspace_id=$1),0)+COALESCE((SELECT SUM(size) FROM blob WHERE workspace_id=$2),0)`, workspaceID, workspaceID).Scan(&used)
		// A snapshot frees what it covers, so it is checked after the deletion below.
		if o.Kind != "snapshot" && used+int64(len(o.Data)) > quota {
			return PushResult{}, ErrQuota
		}
	}
	var removed int64
	if o.Kind == "snapshot" {
		res, err := tx.ExecContext(ctx, `DELETE FROM entry WHERE workspace_id=$1 AND seq<=$2`, workspaceID, o.CoversSeq)
		if err != nil {
			return PushResult{}, err
		}
		removed, _ = res.RowsAffected()
		if quota > 0 {
			var used int64
			tx.QueryRowContext(ctx, `SELECT COALESCE((SELECT SUM(size) FROM entry WHERE workspace_id=$1),0)+COALESCE((SELECT SUM(size) FROM blob WHERE workspace_id=$2),0)`, workspaceID, workspaceID).Scan(&used)
			if used+int64(len(o.Data)) > quota {
				return PushResult{}, ErrQuota
			}
		}
	}
	head++
	if _, err := tx.ExecContext(ctx, `INSERT INTO entry(workspace_id,seq,entry_id,device_id,kind,covers_seq,created_at,size,data) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
		workspaceID, head, o.EntryID, o.DeviceID, o.Kind, o.CoversSeq, s.millis(), len(o.Data), o.Data); err != nil {
		return PushResult{}, err
	}
	if _, err := tx.ExecContext(ctx, `UPDATE workspace SET head_seq=$1 WHERE id=$2`, head, workspaceID); err != nil {
		return PushResult{}, err
	}
	if err := tx.Commit(); err != nil {
		return PushResult{}, err
	}
	s.notify(workspaceID, head)
	return PushResult{Seq: head, Head: head, Created: true, Removed: removed}, nil
}

// Pull returns the entries after `after`, at most limit entries and about
// maxBytes of data (always at least one). skipDevice leaves out that device's
// own entries. more says that entries remain.
func (s *Store) Pull(ctx context.Context, workspaceID string, after int64, limit int, maxBytes int64, skipDevice string) (entries []Entry, next, head int64, more bool, err error) {
	next = after
	head, err = s.Head(ctx, workspaceID)
	if err != nil {
		return nil, 0, 0, false, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT seq,entry_id,device_id,kind,covers_seq,created_at,size,data FROM entry WHERE workspace_id=$1 AND seq>$2 ORDER BY seq LIMIT $3`,
		workspaceID, after, limit+1)
	if err != nil {
		return nil, 0, 0, false, err
	}
	defer rows.Close()
	var total int64
	for rows.Next() {
		var e Entry
		if err := rows.Scan(&e.Seq, &e.EntryID, &e.DeviceID, &e.Kind, &e.CoversSeq, &e.CreatedAt, &e.Size, &e.Data); err != nil {
			return nil, 0, 0, false, err
		}
		if len(entries) >= limit || (len(entries) > 0 && total+e.Size > maxBytes) {
			more = true
			break
		}
		total += e.Size
		next = e.Seq
		if skipDevice != "" && e.DeviceID == skipDevice && e.Kind != "snapshot" {
			continue // the caller's cursor still moves: next
		}
		entries = append(entries, e)
	}
	return entries, next, head, more, rows.Err()
}

func (s *Store) Head(ctx context.Context, workspaceID string) (int64, error) {
	var head int64
	err := s.db.QueryRowContext(ctx, `SELECT head_seq FROM workspace WHERE id=$1`, workspaceID).Scan(&head)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, ErrNotFound
	}
	return head, err
}

// Ack records the highest seq a device asked after.
func (s *Store) Ack(ctx context.Context, deviceID string, seq int64) {
	s.db.ExecContext(ctx, `UPDATE device SET acked_seq=$1 WHERE id=$2 AND acked_seq<$3`, seq, deviceID, seq)
}

// ---- blobs index ----

func (s *Store) BlobSize(ctx context.Context, workspaceID, hash string) (int64, bool, error) {
	var size int64
	err := s.db.QueryRowContext(ctx, `SELECT size FROM blob WHERE workspace_id=$1 AND hash=$2`, workspaceID, hash).Scan(&size)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, false, nil
	}
	return size, err == nil, err
}

// MissingBlobs returns the hashes not stored.
func (s *Store) MissingBlobs(ctx context.Context, workspaceID string, hashes []string) ([]string, error) {
	missing := []string{}
	for _, h := range hashes {
		_, ok, err := s.BlobSize(ctx, workspaceID, h)
		if err != nil {
			return nil, err
		}
		if !ok {
			missing = append(missing, h)
		}
	}
	return missing, nil
}

// UsedBytes is what the workspace stores: entries and blobs.
func (s *Store) UsedBytes(ctx context.Context, workspaceID string) (int64, error) {
	var used int64
	err := s.db.QueryRowContext(ctx, `SELECT COALESCE((SELECT SUM(size) FROM entry WHERE workspace_id=$1),0)+COALESCE((SELECT SUM(size) FROM blob WHERE workspace_id=$2),0)`, workspaceID, workspaceID).Scan(&used)
	return used, err
}

// AddBlob records a complete blob. It reports false when it already existed.
func (s *Store) AddBlob(ctx context.Context, workspaceID, hash string, size int64) (bool, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return false, err
	}
	defer tx.Rollback()
	res, err := tx.ExecContext(ctx, `INSERT INTO blob(workspace_id,hash,size,created_at) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING`, workspaceID, hash, size, s.millis())
	if err != nil {
		return false, err
	}
	n, _ := res.RowsAffected()
	if _, err := tx.ExecContext(ctx, `DELETE FROM upload WHERE workspace_id=$1 AND hash=$2`, workspaceID, hash); err != nil {
		return false, err
	}
	return n > 0, tx.Commit()
}

type Upload struct {
	Hash   string
	Length int64
}

func (s *Store) GetUpload(ctx context.Context, workspaceID, hash string) (Upload, bool, error) {
	u := Upload{Hash: hash}
	err := s.db.QueryRowContext(ctx, `SELECT length FROM upload WHERE workspace_id=$1 AND hash=$2`, workspaceID, hash).Scan(&u.Length)
	if errors.Is(err, sql.ErrNoRows) {
		return u, false, nil
	}
	return u, err == nil, err
}

func (s *Store) StartUpload(ctx context.Context, workspaceID, hash string, length int64) error {
	now := s.millis()
	_, err := s.db.ExecContext(ctx, `INSERT INTO upload(workspace_id,hash,length,created_at,updated_at) VALUES($1,$2,$3,$4,$5)
	  ON CONFLICT(workspace_id,hash) DO UPDATE SET updated_at=excluded.updated_at`, workspaceID, hash, length, now, now)
	return err
}

func (s *Store) TouchUpload(ctx context.Context, workspaceID, hash string) {
	s.db.ExecContext(ctx, `UPDATE upload SET updated_at=$1 WHERE workspace_id=$2 AND hash=$3`, s.millis(), workspaceID, hash)
}

func (s *Store) DropUpload(ctx context.Context, workspaceID, hash string) {
	s.db.ExecContext(ctx, `DELETE FROM upload WHERE workspace_id=$1 AND hash=$2`, workspaceID, hash)
}

// SweepCandidates returns the blobs not in keep and created before the cutoff.
func (s *Store) SweepCandidates(ctx context.Context, workspaceID string, keep map[string]bool, olderThan time.Duration) ([]Blob, error) {
	cutoff := s.now().Add(-olderThan).UnixMilli()
	rows, err := s.db.QueryContext(ctx, `SELECT hash,size,created_at FROM blob WHERE workspace_id=$1 AND created_at<$2`, workspaceID, cutoff)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Blob
	for rows.Next() {
		var b Blob
		if err := rows.Scan(&b.Hash, &b.Size, &b.CreatedAt); err != nil {
			return nil, err
		}
		if !keep[b.Hash] {
			out = append(out, b)
		}
	}
	return out, rows.Err()
}

func (s *Store) DeleteBlob(ctx context.Context, workspaceID, hash string) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM blob WHERE workspace_id=$1 AND hash=$2`, workspaceID, hash)
	return err
}

// AllBlobs lists a workspace's blobs (for `check`).
func (s *Store) AllBlobs(ctx context.Context, workspaceID string) ([]Blob, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT hash,size,created_at FROM blob WHERE workspace_id=$1`, workspaceID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Blob
	for rows.Next() {
		var b Blob
		if err := rows.Scan(&b.Hash, &b.Size, &b.CreatedAt); err != nil {
			return nil, err
		}
		out = append(out, b)
	}
	return out, rows.Err()
}

// ---- housekeeping ----

type StaleUpload struct{ WorkspaceID, Hash string }

// Housekeeping removes expired invites and returns the uploads idle for more
// than maxIdle (the caller deletes their files).
func (s *Store) Housekeeping(ctx context.Context, maxIdle time.Duration) ([]StaleUpload, error) {
	if _, err := s.db.ExecContext(ctx, `DELETE FROM invite WHERE expires_at<$1`, s.millis()); err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT workspace_id,hash FROM upload WHERE updated_at<$1`, s.now().Add(-maxIdle).UnixMilli())
	if err != nil {
		return nil, err
	}
	var stale []StaleUpload
	for rows.Next() {
		var u StaleUpload
		if err := rows.Scan(&u.WorkspaceID, &u.Hash); err != nil {
			rows.Close()
			return nil, err
		}
		stale = append(stale, u)
	}
	rows.Close()
	for _, u := range stale {
		s.db.ExecContext(ctx, `DELETE FROM upload WHERE workspace_id=$1 AND hash=$2`, u.WorkspaceID, u.Hash)
	}
	return stale, nil
}

// Check verifies that the database answers and that the schema is current.
func (s *Store) Check(ctx context.Context) error {
	var raw string
	if err := s.db.QueryRowContext(ctx, `SELECT value FROM meta WHERE key='schema_version'`).Scan(&raw); err != nil {
		return err
	}
	if raw != fmt.Sprint(len(migrations)) {
		return fmt.Errorf("schema version %s, expected %d", raw, len(migrations))
	}
	return nil
}

// Ping is for the health check.
func (s *Store) Ping(ctx context.Context) error { return s.db.PingContext(ctx) }

// ---- head notifications (SSE) ----

type hub struct {
	mu   sync.Mutex
	subs map[chan int64]struct{}
}

func (s *Store) hubOf(ws string) *hub {
	h, _ := s.watch.LoadOrStore(ws, &hub{subs: map[chan int64]struct{}{}})
	return h.(*hub)
}

// Subscribe returns a channel that receives the head after each change, and
// a function that ends the subscription.
func (s *Store) Subscribe(ws string) (<-chan int64, func()) {
	h := s.hubOf(ws)
	ch := make(chan int64, 1)
	h.mu.Lock()
	h.subs[ch] = struct{}{}
	h.mu.Unlock()
	return ch, func() {
		h.mu.Lock()
		delete(h.subs, ch)
		h.mu.Unlock()
	}
}

func (s *Store) notify(ws string, head int64) {
	h := s.hubOf(ws)
	h.mu.Lock()
	defer h.mu.Unlock()
	for ch := range h.subs {
		select {
		case ch <- head:
		default:
			// A slow reader keeps its pending value; replace it by the newer one.
			select {
			case <-ch:
			default:
			}
			select {
			case ch <- head:
			default:
			}
		}
	}
}

// Exec runs a statement; it is only for tests.
func (s *Store) Exec(q string, args ...any) error {
	_, err := s.db.Exec(q, args...)
	return err
}
