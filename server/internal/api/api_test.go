package api

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cephal-dev/cephal/server/internal/blobs"
	"github.com/cephal-dev/cephal/server/internal/config"
	"github.com/cephal-dev/cephal/server/internal/store"
	"github.com/cephal-dev/cephal/server/internal/testdb"
)

type env struct {
	t   *testing.T
	st  *store.Store
	srv *httptest.Server
	cfg *config.Config
}

func setup(t *testing.T, mut func(*config.Config)) *env {
	t.Helper()
	st, err := store.Open(context.Background(), testdb.New(t))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { st.Close() })
	bl, err := blobs.New(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{MaxEntryBytes: 1 << 20, MaxBlobBytes: 1 << 20, MaxPull: 50, InviteTTL: time.Hour}
	if mut != nil {
		mut(cfg)
	}
	s := New(cfg, st, bl, slog.New(slog.NewTextHandler(io.Discard, nil)), "test")
	ts := httptest.NewServer(s.Handler())
	t.Cleanup(ts.Close)
	return &env{t, st, ts, cfg}
}

type device struct {
	e     *env
	token string
	id    string
	ws    string
}

func (e *env) invite(ws string) string {
	code, _, err := e.st.CreateInvite(context.Background(), ws, "", time.Hour)
	if err != nil {
		e.t.Fatal(err)
	}
	return code
}

func (e *env) workspace(quota int64) string {
	w, err := e.st.CreateWorkspace(context.Background(), "w", quota)
	if err != nil {
		e.t.Fatal(err)
	}
	return w.ID
}

func (e *env) enroll(ws string) *device {
	body := fmt.Sprintf(`{"invite":%q,"name":"d","platform":"linux","client_id":"abc"}`, e.invite(ws))
	resp, err := http.Post(e.srv.URL+"/v1/enroll", "application/json", strings.NewReader(body))
	if err != nil {
		e.t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 201 {
		b, _ := io.ReadAll(resp.Body)
		e.t.Fatalf("enroll: %d %s", resp.StatusCode, b)
	}
	var out struct {
		WorkspaceID string `json:"workspace_id"`
		DeviceID    string `json:"device_id"`
		Token       string `json:"token"`
	}
	json.NewDecoder(resp.Body).Decode(&out)
	return &device{e, out.Token, out.DeviceID, out.WorkspaceID}
}

func (d *device) do(method, path string, body io.Reader, hdr map[string]string) (*http.Response, []byte) {
	req, _ := http.NewRequest(method, d.e.srv.URL+path, body)
	if d.token != "" {
		req.Header.Set("Authorization", "Bearer "+d.token)
	}
	for k, v := range hdr {
		req.Header.Set(k, v)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		d.e.t.Fatal(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	return resp, b
}

func (d *device) push(id string, data []byte) (int, map[string]any) {
	resp, b := d.do("POST", "/v1/changes", bytes.NewReader(data), map[string]string{"X-Cephal-Entry-Id": id})
	var m map[string]any
	json.Unmarshal(b, &m)
	return resp.StatusCode, m
}

type pulled struct {
	Entries []struct {
		Seq      int64  `json:"seq"`
		DeviceID string `json:"device_id"`
		Kind     string `json:"kind"`
		Data     []byte `json:"data"`
	} `json:"entries"`
	Next int64 `json:"next"`
	Head int64 `json:"head_seq"`
	More bool  `json:"more"`
}

func (d *device) pull(after int64, query string) pulled {
	_, b := d.do("GET", fmt.Sprintf("/v1/changes?after=%d%s", after, query), nil, nil)
	var p pulled
	if err := json.Unmarshal(b, &p); err != nil {
		d.e.t.Fatalf("%v: %s", err, b)
	}
	return p
}

func sum(b []byte) string { h := sha256.Sum256(b); return hex.EncodeToString(h[:]) }

func TestPublicRoutes(t *testing.T) {
	e := setup(t, nil)
	r, _ := http.Get(e.srv.URL + "/healthz")
	if r.StatusCode != 200 {
		t.Fatal(r.StatusCode)
	}
	r, _ = http.Get(e.srv.URL + "/v1/info")
	var info map[string]any
	json.NewDecoder(r.Body).Decode(&info)
	if info["name"] != "cephal-server" || r.Header.Get("X-Cephal-Protocol") != "1" {
		t.Fatalf("%v %v", info, r.Header)
	}
}

func TestAuthRequired(t *testing.T) {
	e := setup(t, nil)
	anon := &device{e: e}
	for _, p := range []string{"/v1/workspace", "/v1/devices", "/v1/changes", "/v1/events"} {
		if r, _ := anon.do("GET", p, nil, nil); r.StatusCode != 401 {
			t.Errorf("%s: %d", p, r.StatusCode)
		}
	}
	bad := &device{e: e, token: "garbage"}
	if r, _ := bad.do("GET", "/v1/workspace", nil, nil); r.StatusCode != 401 {
		t.Errorf("bad token: %d", r.StatusCode)
	}
}

func TestEnrollRules(t *testing.T) {
	e := setup(t, nil)
	ws := e.workspace(0)
	code := e.invite(ws)
	post := func(c string) int {
		r, _ := http.Post(e.srv.URL+"/v1/enroll", "application/json", strings.NewReader(fmt.Sprintf(`{"invite":%q,"name":"x"}`, c)))
		return r.StatusCode
	}
	if post(code) != 201 {
		t.Fatal("first use refused")
	}
	if post(code) != 400 {
		t.Fatal("second use accepted")
	}
	if post("") != 400 {
		t.Fatal("empty invite accepted")
	}
}

func TestEnrollRateLimit(t *testing.T) {
	e := setup(t, nil)
	var last int
	for i := 0; i < 30; i++ {
		r, _ := http.Post(e.srv.URL+"/v1/enroll", "application/json", strings.NewReader(`{"invite":"nope"}`))
		last = r.StatusCode
	}
	if last != 429 {
		t.Fatalf("last status %d", last)
	}
}

func TestPushPullAndWorkspaceIsolation(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	b := e.enroll(a.ws) // same workspace
	other := e.enroll(e.workspace(0))

	code, m := a.push("entry-0001", []byte("hello"))
	if code != 201 || m["seq"].(float64) != 1 {
		t.Fatalf("%d %v", code, m)
	}
	if code, _ := a.push("entry-0001", []byte("hello")); code != 200 {
		t.Fatalf("retry: %d", code)
	}
	p := b.pull(0, "")
	if len(p.Entries) != 1 || string(p.Entries[0].Data) != "hello" || p.Head != 1 {
		t.Fatalf("%+v", p)
	}
	// a does not get its own entry back, unless it asks, but its cursor moves.
	p = a.pull(0, "")
	if len(p.Entries) != 0 || p.Next != 1 {
		t.Fatalf("%+v", p)
	}
	if p = a.pull(0, "&own=1"); len(p.Entries) != 1 {
		t.Fatalf("%+v", p)
	}
	// Another workspace sees nothing.
	if p = other.pull(0, "&own=1"); len(p.Entries) != 0 || p.Head != 0 {
		t.Fatalf("leak: %+v", p)
	}
}

func TestPushLimits(t *testing.T) {
	e := setup(t, func(c *config.Config) { c.MaxEntryBytes = 100 })
	a := e.enroll(e.workspace(0))
	if code, _ := a.push("entry-0001", make([]byte, 101)); code != 413 {
		t.Errorf("too large: %d", code)
	}
	if code, _ := a.push("entry-0002", nil); code != 400 {
		t.Errorf("empty: %d", code)
	}
	if code, _ := a.push("x", []byte("a")); code != 400 {
		t.Errorf("bad id: %d", code)
	}
}

func TestSnapshotFlow(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	late := e.enroll(a.ws)
	for i := 0; i < 4; i++ {
		a.push(fmt.Sprintf("entry-%04d", i), []byte{byte(i)})
	}
	r, b := a.do("POST", "/v1/snapshot?covers=3", strings.NewReader("SNAP"), map[string]string{"X-Cephal-Entry-Id": "snap-0001"})
	if r.StatusCode != 201 || !strings.Contains(string(b), `"removed":3`) {
		t.Fatalf("%d %s", r.StatusCode, b)
	}
	p := late.pull(0, "")
	if len(p.Entries) != 2 || p.Entries[0].Seq != 4 || p.Entries[1].Kind != "snapshot" {
		t.Fatalf("%+v", p)
	}
	if r, _ = a.do("POST", "/v1/snapshot?covers=99", strings.NewReader("S"), map[string]string{"X-Cephal-Entry-Id": "snap-0002"}); r.StatusCode != 400 {
		t.Fatalf("covers past head: %d", r.StatusCode)
	}
}

func TestDevices(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	b := e.enroll(a.ws)
	other := e.enroll(e.workspace(0))

	_, body := a.do("GET", "/v1/devices", nil, nil)
	if strings.Contains(string(body), "token") || strings.Count(string(body), `"id"`) != 2 {
		t.Fatalf("%s", body)
	}
	if r, _ := a.do("PATCH", "/v1/devices/"+b.id, strings.NewReader(`{"name":"renamed"}`), nil); r.StatusCode != 204 {
		t.Fatalf("rename %d", r.StatusCode)
	}
	if r, _ := other.do("DELETE", "/v1/devices/"+b.id, nil, nil); r.StatusCode != 404 {
		t.Fatalf("cross-workspace revoke: %d", r.StatusCode)
	}
	if r, _ := a.do("DELETE", "/v1/devices/"+b.id, nil, nil); r.StatusCode != 204 {
		t.Fatalf("revoke %d", r.StatusCode)
	}
	if r, _ := b.do("GET", "/v1/workspace", nil, nil); r.StatusCode != 401 {
		t.Fatalf("revoked device still in: %d", r.StatusCode)
	}
}

func TestInviteFromDevice(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	_, b := a.do("POST", "/v1/invites", nil, nil)
	var out struct{ Invite string }
	json.Unmarshal(b, &out)
	r, _ := http.Post(e.srv.URL+"/v1/enroll", "application/json", strings.NewReader(fmt.Sprintf(`{"invite":%q,"name":"new"}`, out.Invite)))
	if r.StatusCode != 201 {
		t.Fatalf("%d", r.StatusCode)
	}
}

func TestEvents(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	req, _ := http.NewRequest("GET", e.srv.URL+"/v1/events", nil)
	req.Header.Set("Authorization", "Bearer "+a.token)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	resp, err := http.DefaultClient.Do(req.WithContext(ctx))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	read := func() string {
		buf := make([]byte, 256)
		n, _ := resp.Body.Read(buf)
		return string(buf[:n])
	}
	if s := read(); !strings.Contains(s, `"head_seq":0`) {
		t.Fatalf("first event: %q", s)
	}
	go a.push("entry-0001", []byte("x"))
	if s := read(); !strings.Contains(s, `"head_seq":1`) {
		t.Fatalf("second event: %q", s)
	}
}

func TestBlobWhole(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	data := []byte("encrypted file bytes")
	h := sum(data)
	_, b := a.do("POST", "/v1/blobs/missing", strings.NewReader(fmt.Sprintf(`{"hashes":[%q]}`, h)), nil)
	if !strings.Contains(string(b), h) {
		t.Fatalf("%s", b)
	}
	if r, _ := a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data), map[string]string{"Upload-Length": fmt.Sprint(len(data))}); r.StatusCode != 201 {
		t.Fatalf("put %d", r.StatusCode)
	}
	if r, _ := a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data), nil); r.StatusCode != 200 {
		t.Fatalf("second put %d", r.StatusCode)
	}
	r, got := a.do("GET", "/v1/blobs/"+h, nil, nil)
	if r.StatusCode != 200 || !bytes.Equal(got, data) || r.Header.Get("ETag") == "" {
		t.Fatalf("get %d %q", r.StatusCode, got)
	}
	r, got = a.do("GET", "/v1/blobs/"+h, nil, map[string]string{"Range": "bytes=10-"})
	if r.StatusCode != 206 || string(got) != string(data[10:]) {
		t.Fatalf("range %d %q", r.StatusCode, got)
	}
	if r, _ = a.do("HEAD", "/v1/blobs/"+h, nil, nil); r.StatusCode != 200 || r.Header.Get("Content-Length") != fmt.Sprint(len(data)) {
		t.Fatalf("head %d", r.StatusCode)
	}
	_, b = a.do("POST", "/v1/blobs/missing", strings.NewReader(fmt.Sprintf(`{"hashes":[%q]}`, h)), nil)
	if strings.Contains(string(b), h) {
		t.Fatalf("still missing: %s", b)
	}
}

func TestBlobIsPerWorkspace(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	o := e.enroll(e.workspace(0))
	data := []byte("secret")
	h := sum(data)
	a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data), map[string]string{"Upload-Length": "6"})
	if r, _ := o.do("GET", "/v1/blobs/"+h, nil, nil); r.StatusCode != 404 {
		t.Fatalf("other workspace reads it: %d", r.StatusCode)
	}
}

func TestBlobResumed(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	data := bytes.Repeat([]byte("0123456789"), 100)
	h := sum(data)
	r, _ := a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data[:300]), map[string]string{"Upload-Length": "1000"})
	if r.StatusCode != 204 || r.Header.Get("Upload-Offset") != "300" {
		t.Fatalf("%d %v", r.StatusCode, r.Header)
	}
	r, _ = a.do("HEAD", "/v1/blobs/"+h, nil, nil)
	if r.StatusCode != 404 || r.Header.Get("Upload-Offset") != "300" {
		t.Fatalf("head %d %v", r.StatusCode, r.Header)
	}
	// A wrong offset is told where to resume.
	r, _ = a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data[500:]), map[string]string{"Upload-Offset": "500"})
	if r.StatusCode != 409 || r.Header.Get("Upload-Offset") != "300" {
		t.Fatalf("%d %v", r.StatusCode, r.Header)
	}
	r, _ = a.do("PUT", "/v1/blobs/"+h, bytes.NewReader(data[300:]), map[string]string{"Upload-Offset": "300"})
	if r.StatusCode != 201 {
		t.Fatalf("finish %d", r.StatusCode)
	}
	_, got := a.do("GET", "/v1/blobs/"+h, nil, nil)
	if !bytes.Equal(got, data) {
		t.Fatal("content differs")
	}
}

func TestBlobWrongHash(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	h := sum([]byte("expected"))
	r, _ := a.do("PUT", "/v1/blobs/"+h, strings.NewReader("different"), map[string]string{"Upload-Length": "9"})
	if r.StatusCode != 422 {
		t.Fatalf("%d", r.StatusCode)
	}
	if r, _ = a.do("GET", "/v1/blobs/"+h, nil, nil); r.StatusCode != 404 {
		t.Fatalf("a bad blob exists: %d", r.StatusCode)
	}
	// And the upload is gone: the right bytes can start again at 0.
	if r, _ = a.do("PUT", "/v1/blobs/"+h, strings.NewReader("expected"), map[string]string{"Upload-Length": "8"}); r.StatusCode != 201 {
		t.Fatalf("retry %d", r.StatusCode)
	}
}

func TestBlobBadNamesAndLimits(t *testing.T) {
	e := setup(t, func(c *config.Config) { c.MaxBlobBytes = 10 })
	a := e.enroll(e.workspace(0))
	for _, n := range []string{"..%2f..%2fetc%2fpasswd", "ABC", strings.Repeat("g", 64), "abc"} {
		if r, _ := a.do("PUT", "/v1/blobs/"+n, strings.NewReader("x"), map[string]string{"Upload-Length": "1"}); r.StatusCode != 400 && r.StatusCode != 404 {
			t.Errorf("%s: %d", n, r.StatusCode)
		}
	}
	h := sum([]byte("x"))
	if r, _ := a.do("PUT", "/v1/blobs/"+h, strings.NewReader("x"), map[string]string{"Upload-Length": "11"}); r.StatusCode != 413 {
		t.Errorf("too large: %d", r.StatusCode)
	}
	if r, _ := a.do("PUT", "/v1/blobs/"+h, strings.NewReader("x"), nil); r.StatusCode != 400 {
		t.Errorf("no length: %d", r.StatusCode)
	}
}

func TestBlobQuota(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(5))
	h := sum([]byte("0123456789"))
	if r, _ := a.do("PUT", "/v1/blobs/"+h, strings.NewReader("0123456789"), map[string]string{"Upload-Length": "10"}); r.StatusCode != 507 {
		t.Fatalf("%d", r.StatusCode)
	}
}

func TestSweep(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	keep, drop, fresh := []byte("keep"), []byte("drop"), []byte("fresh")
	for _, d := range [][]byte{keep, drop, fresh} {
		a.do("PUT", "/v1/blobs/"+sum(d), bytes.NewReader(d), map[string]string{"Upload-Length": fmt.Sprint(len(d))})
	}
	// Make the first two old.
	e.st.Exec(`UPDATE blob SET created_at = created_at - 8*24*3600*1000 WHERE hash IN ('` + sum(keep) + `','` + sum(drop) + `')`)
	_, b := a.do("POST", "/v1/blobs/sweep", strings.NewReader(fmt.Sprintf(`{"keep":[%q]}`, sum(keep))), nil)
	if !strings.Contains(string(b), `"deleted":1`) {
		t.Fatalf("%s", b)
	}
	for d, want := range map[string]int{sum(keep): 200, sum(drop): 404, sum(fresh): 200} {
		if r, _ := a.do("GET", "/v1/blobs/"+d, nil, nil); r.StatusCode != want {
			t.Errorf("%s: %d want %d", d[:6], r.StatusCode, want)
		}
	}
}

func TestTwoDevicesAndALateOne(t *testing.T) {
	e := setup(t, nil)
	a := e.enroll(e.workspace(0))
	b := e.enroll(a.ws)
	for i := 0; i < 6; i++ {
		d := a
		if i%2 == 1 {
			d = b
		}
		d.push(fmt.Sprintf("entry-%04d", i), []byte{byte(i)})
	}
	a.do("POST", "/v1/snapshot?covers=4", strings.NewReader("S"), map[string]string{"X-Cephal-Entry-Id": "snap-0001"})
	late := e.enroll(a.ws)
	var got []string
	after := int64(0)
	for {
		p := late.pull(after, "&limit=2")
		for _, en := range p.Entries {
			got = append(got, fmt.Sprintf("%d:%s", en.Seq, en.Kind))
		}
		after = p.Next
		if !p.More {
			break
		}
	}
	if fmt.Sprint(got) != "[5:changes 6:changes 7:snapshot]" {
		t.Fatalf("%v", got)
	}
}
