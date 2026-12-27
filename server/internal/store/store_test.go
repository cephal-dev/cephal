package store

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/cephal-dev/cephal/server/internal/testdb"
)

func open(t *testing.T) *Store {
	t.Helper()
	s, err := Open(context.Background(), testdb.New(t))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func workspaceWithDevice(t *testing.T, s *Store) (Workspace, Enrolment) {
	t.Helper()
	ctx := context.Background()
	w, err := s.CreateWorkspace(ctx, "test", 0)
	if err != nil {
		t.Fatal(err)
	}
	code, _, err := s.CreateInvite(ctx, w.ID, "", time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	e, err := s.Enroll(ctx, code, "dev", "linux", "c1")
	if err != nil {
		t.Fatal(err)
	}
	return w, e
}

func TestMigrateTwice(t *testing.T) {
	url := testdb.New(t)
	for i := 0; i < 2; i++ {
		s, err := Open(context.Background(), url)
		if err != nil {
			t.Fatal(err)
		}
		if err := s.Check(context.Background()); err != nil {
			t.Fatal(err)
		}
		s.Close()
	}
}

func TestInviteIsUsedOnce(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, _ := s.CreateWorkspace(ctx, "w", 0)
	code, _, _ := s.CreateInvite(ctx, w.ID, "", time.Hour)

	var wg sync.WaitGroup
	var ok, bad int32
	var mu sync.Mutex
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := s.Enroll(ctx, code, "d", "linux", "x")
			mu.Lock()
			defer mu.Unlock()
			if err == nil {
				ok++
			} else if errors.Is(err, ErrInvalidInvite) {
				bad++
			} else {
				t.Error(err)
			}
		}()
	}
	wg.Wait()
	if ok != 1 || bad != 7 {
		t.Fatalf("ok=%d bad=%d", ok, bad)
	}
}

func TestExpiredInvite(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, _ := s.CreateWorkspace(ctx, "w", 0)
	code, _, _ := s.CreateInvite(ctx, w.ID, "", time.Minute)
	s.now = func() time.Time { return time.Now().Add(time.Hour) }
	if _, err := s.Enroll(ctx, code, "d", "linux", "x"); !errors.Is(err, ErrInvalidInvite) {
		t.Fatalf("got %v", err)
	}
}

func TestAuthenticateAndRevoke(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	d, err := s.Authenticate(ctx, e.Token, "1.2.3.4")
	if err != nil || d.WorkspaceID != w.ID || d.ID != e.DeviceID {
		t.Fatalf("%v %+v", err, d)
	}
	if _, err := s.Authenticate(ctx, "nope", ""); !errors.Is(err, ErrNotFound) {
		t.Fatalf("got %v", err)
	}
	if err := s.RevokeDevice(ctx, w.ID, e.DeviceID); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Authenticate(ctx, e.Token, ""); !errors.Is(err, ErrNotFound) {
		t.Fatalf("revoked token still works: %v", err)
	}
}

func TestRevokeOtherWorkspaceRefused(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	_, e1 := workspaceWithDevice(t, s)
	w2, _ := workspaceWithDevice(t, s)
	if err := s.RevokeDevice(ctx, w2.ID, e1.DeviceID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("got %v", err)
	}
}

func TestPushIsIdempotent(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	o := PushOptions{EntryID: "entry-0001", DeviceID: e.DeviceID, Kind: "changes", Data: []byte("a")}
	r1, err := s.Push(ctx, w.ID, o)
	if err != nil || !r1.Created || r1.Seq != 1 {
		t.Fatalf("%v %+v", err, r1)
	}
	r2, err := s.Push(ctx, w.ID, o)
	if err != nil || r2.Created || r2.Seq != 1 || r2.Head != 1 {
		t.Fatalf("%v %+v", err, r2)
	}
}

func TestSeqHasNoGapUnderConcurrency(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	var wg sync.WaitGroup
	const n = 40
	for i := 0; i < n; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			_, err := s.Push(ctx, w.ID, PushOptions{EntryID: fmt.Sprintf("entry-%04d", i), DeviceID: e.DeviceID, Kind: "changes", Data: []byte{byte(i)}})
			if err != nil {
				t.Error(err)
			}
		}(i)
	}
	wg.Wait()
	entries, next, head, more, err := s.Pull(ctx, w.ID, 0, 1000, 1<<30, "")
	if err != nil || more || head != n || next != n || len(entries) != n {
		t.Fatalf("%v more=%v head=%d next=%d len=%d", err, more, head, next, len(entries))
	}
	for i, en := range entries {
		if en.Seq != int64(i+1) {
			t.Fatalf("gap at %d: seq %d", i, en.Seq)
		}
	}
}

func TestPullPagingAndOwn(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	for i := 0; i < 5; i++ {
		dev := e.DeviceID
		if i%2 == 1 {
			dev = "other"
		}
		s.Push(ctx, w.ID, PushOptions{EntryID: fmt.Sprintf("entry-%04d", i), DeviceID: dev, Kind: "changes", Data: []byte("xx")})
	}
	entries, next, _, more, _ := s.Pull(ctx, w.ID, 0, 2, 1<<20, "")
	if len(entries) != 2 || !more || next != 2 {
		t.Fatalf("%d %v %d", len(entries), more, next)
	}
	// Own entries skipped, the cursor still moves.
	entries, next, _, more, _ = s.Pull(ctx, w.ID, 0, 10, 1<<20, e.DeviceID)
	if len(entries) != 2 || more || next != 5 {
		t.Fatalf("%d %v %d", len(entries), more, next)
	}
	// A byte cap still returns one entry.
	entries, _, _, more, _ = s.Pull(ctx, w.ID, 0, 10, 1, "")
	if len(entries) != 1 || !more {
		t.Fatalf("%d %v", len(entries), more)
	}
}

func TestSnapshotDeletesWhatItCoversOnly(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	for i := 0; i < 5; i++ {
		s.Push(ctx, w.ID, PushOptions{EntryID: fmt.Sprintf("entry-%04d", i), DeviceID: e.DeviceID, Kind: "changes", Data: []byte("x")})
	}
	r, err := s.Push(ctx, w.ID, PushOptions{EntryID: "snap-0001", DeviceID: e.DeviceID, Kind: "snapshot", CoversSeq: 3, Data: []byte("S")})
	if err != nil || r.Seq != 6 || r.Removed != 3 {
		t.Fatalf("%v %+v", err, r)
	}
	entries, _, _, _, _ := s.Pull(ctx, w.ID, 0, 100, 1<<20, "")
	var seqs []int64
	for _, en := range entries {
		seqs = append(seqs, en.Seq)
	}
	if fmt.Sprint(seqs) != "[4 5 6]" {
		t.Fatalf("got %v", seqs)
	}
	if _, err := s.Push(ctx, w.ID, PushOptions{EntryID: "snap-0002", DeviceID: e.DeviceID, Kind: "snapshot", CoversSeq: 99, Data: []byte("S")}); !errors.Is(err, ErrBadCovers) {
		t.Fatalf("got %v", err)
	}
}

func TestQuota(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, _ := s.CreateWorkspace(ctx, "q", 10)
	if _, err := s.Push(ctx, w.ID, PushOptions{EntryID: "entry-0001", DeviceID: "d", Kind: "changes", Data: make([]byte, 8)}); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Push(ctx, w.ID, PushOptions{EntryID: "entry-0002", DeviceID: "d", Kind: "changes", Data: make([]byte, 8)}); !errors.Is(err, ErrQuota) {
		t.Fatalf("got %v", err)
	}
	// A snapshot that frees room is accepted.
	if _, err := s.Push(ctx, w.ID, PushOptions{EntryID: "snap-0001", DeviceID: "d", Kind: "snapshot", CoversSeq: 1, Data: make([]byte, 8)}); err != nil {
		t.Fatal(err)
	}
}

func TestDeleteWorkspaceCascades(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	s.Push(ctx, w.ID, PushOptions{EntryID: "entry-0001", DeviceID: e.DeviceID, Kind: "changes", Data: []byte("x")})
	s.AddBlob(ctx, w.ID, "aa", 1)
	if err := s.DeleteWorkspace(ctx, w.ID); err != nil {
		t.Fatal(err)
	}
	for _, q := range []string{"entry", "blob", "device", "invite", "upload"} {
		var n int
		s.db.QueryRow(`SELECT COUNT(*) FROM ` + q).Scan(&n)
		if n != 0 {
			t.Errorf("%s has %d rows", q, n)
		}
	}
}

func TestSubscribeGetsHead(t *testing.T) {
	s := open(t)
	ctx := context.Background()
	w, e := workspaceWithDevice(t, s)
	ch, cancel := s.Subscribe(w.ID)
	defer cancel()
	s.Push(ctx, w.ID, PushOptions{EntryID: "entry-0001", DeviceID: e.DeviceID, Kind: "changes", Data: []byte("x")})
	select {
	case h := <-ch:
		if h != 1 {
			t.Fatalf("head %d", h)
		}
	case <-time.After(time.Second):
		t.Fatal("no notification")
	}
}
