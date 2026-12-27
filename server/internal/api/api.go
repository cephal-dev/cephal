// Package api is the HTTP side of the server (docs/SERVER_DESIGN.md §5).
package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/cephal-dev/cephal/server/internal/auth"
	"github.com/cephal-dev/cephal/server/internal/blobs"
	"github.com/cephal-dev/cephal/server/internal/config"
	"github.com/cephal-dev/cephal/server/internal/store"
)

const (
	Protocol    = 1
	maxJSONBody = 1 << 20
	maxPullData = 8 << 20
)

type Server struct {
	cfg     *config.Config
	store   *store.Store
	blobs   *blobs.Store
	log     *slog.Logger
	version string

	enrollLimit *auth.Limiter
	uploadLocks sync.Map // "ws/hash" -> *sync.Mutex
}

func New(cfg *config.Config, st *store.Store, bl *blobs.Store, log *slog.Logger, version string) *Server {
	return &Server{
		cfg: cfg, store: st, blobs: bl, log: log, version: version,
		enrollLimit: auth.NewLimiter(10, 6*time.Second), // 10 tries, then 10 a minute
	}
}

// Handler builds the routes.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", s.healthz)
	mux.HandleFunc("GET /v1/info", s.info)
	mux.HandleFunc("POST /v1/enroll", s.enroll)

	a := s.authed
	mux.HandleFunc("GET /v1/workspace", a(s.workspace))
	mux.HandleFunc("GET /v1/devices", a(s.listDevices))
	mux.HandleFunc("PATCH /v1/devices/{id}", a(s.renameDevice))
	mux.HandleFunc("DELETE /v1/devices/{id}", a(s.revokeDevice))
	mux.HandleFunc("POST /v1/invites", a(s.createInvite))
	mux.HandleFunc("POST /v1/changes", a(s.push))
	mux.HandleFunc("GET /v1/changes", a(s.pull))
	mux.HandleFunc("GET /v1/events", a(s.events))
	mux.HandleFunc("POST /v1/snapshot", a(s.snapshot))
	mux.HandleFunc("POST /v1/blobs/missing", a(s.blobsMissing))
	mux.HandleFunc("POST /v1/blobs/sweep", a(s.blobsSweep))
	mux.HandleFunc("HEAD /v1/blobs/{hash}", a(s.blobHead))
	mux.HandleFunc("PUT /v1/blobs/{hash}", a(s.blobPut))
	mux.HandleFunc("GET /v1/blobs/{hash}", a(s.blobGet))
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		writeErr(w, 404, "not_found", "no such route")
	})
	return s.middleware(mux)
}

// ---- middleware ----

type statusWriter struct {
	http.ResponseWriter
	status int
	device string
}

func (w *statusWriter) WriteHeader(code int) {
	if w.status == 0 {
		w.status = code
	}
	w.ResponseWriter.WriteHeader(code)
}

func (w *statusWriter) Write(b []byte) (int, error) {
	if w.status == 0 {
		w.status = 200
	}
	return w.ResponseWriter.Write(b)
}

func (w *statusWriter) Flush() {
	if f, ok := w.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (w *statusWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func (s *Server) middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		w.Header().Set("X-Cephal-Protocol", strconv.Itoa(Protocol))
		w.Header().Set("X-Content-Type-Options", "nosniff")
		sw := &statusWriter{ResponseWriter: w}
		defer func() {
			if rec := recover(); rec != nil {
				s.log.Error("panic", "path", r.URL.Path, "error", rec)
				if sw.status == 0 {
					writeErr(sw, 500, "internal", "internal error")
				}
			}
			id := sw.device
			s.log.Info("request", "method", r.Method, "path", r.URL.Path, "status", sw.status,
				"ms", time.Since(start).Milliseconds(), "device", id)
		}()
		next.ServeHTTP(sw, r)
	})
}

func (s *Server) clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	if s.cfg.TrustedProxy != "" && host == s.cfg.TrustedProxy {
		if xf := r.Header.Get("X-Forwarded-For"); xf != "" {
			first := strings.TrimSpace(strings.Split(xf, ",")[0])
			if net.ParseIP(first) != nil {
				return first
			}
		}
	}
	return host
}

func (s *Server) authed(h func(http.ResponseWriter, *http.Request, *store.Device)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		tok, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		if !ok || tok == "" || len(tok) > 200 {
			writeErr(w, 401, "unauthorized", "missing or invalid token")
			return
		}
		dev, err := s.store.Authenticate(r.Context(), tok, s.clientIP(r))
		if errors.Is(err, store.ErrNotFound) {
			writeErr(w, 401, "unauthorized", "missing or invalid token")
			return
		}
		if err != nil {
			s.internal(w, err)
			return
		}
		for x := w; x != nil; {
			if sw, ok := x.(*statusWriter); ok {
				sw.device = dev.ID
				break
			}
			u, ok := x.(interface{ Unwrap() http.ResponseWriter })
			if !ok {
				break
			}
			x = u.Unwrap()
		}
		h(w, r, &dev)
	}
}

// ---- helpers ----

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, code, msg string) {
	writeJSON(w, status, map[string]any{"error": map[string]string{"code": code, "message": msg}})
}

func (s *Server) internal(w http.ResponseWriter, err error) {
	s.log.Error("internal error", "error", err)
	writeErr(w, 500, "internal", "internal error")
}

func readJSON(w http.ResponseWriter, r *http.Request, limit int64, v any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, limit)
	dec := json.NewDecoder(r.Body)
	if err := dec.Decode(v); err != nil {
		var mbe *http.MaxBytesError
		if errors.As(err, &mbe) {
			writeErr(w, 413, "too_large", "body too large")
		} else {
			writeErr(w, 400, "bad_request", "invalid JSON")
		}
		return false
	}
	return true
}

var entryIDRe = regexp.MustCompile(`^[A-Za-z0-9-]{8,64}$`)

func clip(s string, n int) string {
	if r := []rune(s); len(r) > n {
		return string(r[:n])
	}
	return s
}

// ---- public routes ----

func (s *Server) healthz(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()
	if err := s.store.Ping(ctx); err != nil {
		http.Error(w, "database unreachable", 503)
		return
	}
	w.Write([]byte("ok\n"))
}

func (s *Server) info(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, 200, map[string]any{
		"name": "cephal-server", "version": s.version, "protocol": Protocol,
		"limits": map[string]any{
			"max_entry_bytes":  s.cfg.MaxEntryBytes,
			"max_blob_bytes":   s.cfg.MaxBlobBytes,
			"max_pull_entries": s.cfg.MaxPull,
		},
	})
}

func (s *Server) enroll(w http.ResponseWriter, r *http.Request) {
	if !s.enrollLimit.Allow(s.clientIP(r)) {
		writeErr(w, 429, "rate_limited", "too many attempts")
		return
	}
	var req struct {
		Invite   string `json:"invite"`
		Name     string `json:"name"`
		Platform string `json:"platform"`
		ClientID string `json:"client_id"`
	}
	if !readJSON(w, r, maxJSONBody, &req) {
		return
	}
	if req.Invite == "" || len(req.Invite) > 200 {
		writeErr(w, 400, "invalid_invite", "invalid invite")
		return
	}
	name := strings.TrimSpace(clip(req.Name, 80))
	if name == "" {
		name = "Device"
	}
	res, err := s.store.Enroll(r.Context(), req.Invite, name, clip(req.Platform, 40), clip(req.ClientID, 64))
	if errors.Is(err, store.ErrInvalidInvite) {
		writeErr(w, 400, "invalid_invite", "invalid invite")
		return
	}
	if err != nil {
		s.internal(w, err)
		return
	}
	writeJSON(w, 201, map[string]any{
		"workspace_id": res.Workspace.ID, "workspace_name": res.Workspace.Name,
		"device_id": res.DeviceID, "token": res.Token, "head_seq": res.Workspace.HeadSeq,
	})
}

// ---- workspace, devices, invites ----

func (s *Server) workspace(w http.ResponseWriter, r *http.Request, d *store.Device) {
	st, err := s.store.Stats(r.Context(), d.WorkspaceID)
	if err != nil {
		s.internal(w, err)
		return
	}
	writeJSON(w, 200, map[string]any{
		"id": st.ID, "name": st.Name, "created_at": st.CreatedAt, "head_seq": st.HeadSeq,
		"quota_bytes": st.QuotaBytes, "entries": st.Entries, "entry_bytes": st.EntryBytes,
		"blobs": st.Blobs, "blob_bytes": st.BlobBytes, "devices": st.Devices,
	})
}

func (s *Server) listDevices(w http.ResponseWriter, r *http.Request, d *store.Device) {
	devs, err := s.store.ListDevices(r.Context(), d.WorkspaceID, d.ID)
	if err != nil {
		s.internal(w, err)
		return
	}
	if devs == nil {
		devs = []store.Device{}
	}
	writeJSON(w, 200, devs)
}

func (s *Server) renameDevice(w http.ResponseWriter, r *http.Request, d *store.Device) {
	var req struct {
		Name string `json:"name"`
	}
	if !readJSON(w, r, maxJSONBody, &req) {
		return
	}
	name := strings.TrimSpace(clip(req.Name, 80))
	if name == "" {
		writeErr(w, 400, "bad_request", "name is empty")
		return
	}
	err := s.store.RenameDevice(r.Context(), d.WorkspaceID, r.PathValue("id"), name)
	if errors.Is(err, store.ErrNotFound) {
		writeErr(w, 404, "not_found", "no such device")
		return
	}
	if err != nil {
		s.internal(w, err)
		return
	}
	w.WriteHeader(204)
}

func (s *Server) revokeDevice(w http.ResponseWriter, r *http.Request, d *store.Device) {
	err := s.store.RevokeDevice(r.Context(), d.WorkspaceID, r.PathValue("id"))
	if errors.Is(err, store.ErrNotFound) {
		writeErr(w, 404, "not_found", "no such device")
		return
	}
	if err != nil {
		s.internal(w, err)
		return
	}
	w.WriteHeader(204)
}

func (s *Server) createInvite(w http.ResponseWriter, r *http.Request, d *store.Device) {
	code, exp, err := s.store.CreateInvite(r.Context(), d.WorkspaceID, d.ID, s.cfg.InviteTTL)
	if err != nil {
		s.internal(w, err)
		return
	}
	writeJSON(w, 201, map[string]any{"invite": code, "expires_at": exp})
}

// ---- the log ----

func (s *Server) readEntry(w http.ResponseWriter, r *http.Request) (id string, data []byte, ok bool) {
	id = r.Header.Get("X-Cephal-Entry-Id")
	if !entryIDRe.MatchString(id) {
		writeErr(w, 400, "bad_request", "X-Cephal-Entry-Id must be 8 to 64 letters, digits or dashes")
		return "", nil, false
	}
	r.Body = http.MaxBytesReader(w, r.Body, s.cfg.MaxEntryBytes)
	buf, err := io.ReadAll(r.Body)
	if err != nil {
		var mbe *http.MaxBytesError
		if errors.As(err, &mbe) {
			writeErr(w, 413, "entry_too_large", fmt.Sprintf("an entry is at most %d bytes", s.cfg.MaxEntryBytes))
		} else {
			writeErr(w, 400, "bad_request", "cannot read the body")
		}
		return "", nil, false
	}
	if len(buf) == 0 {
		writeErr(w, 400, "bad_request", "empty entry")
		return "", nil, false
	}
	return id, buf, true
}

func (s *Server) pushError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, store.ErrQuota):
		writeErr(w, 507, "quota_exceeded", "the workspace quota is reached")
	case errors.Is(err, store.ErrBadCovers):
		writeErr(w, 400, "bad_request", "covers is above the head")
	default:
		s.internal(w, err)
	}
}

func (s *Server) push(w http.ResponseWriter, r *http.Request, d *store.Device) {
	id, data, ok := s.readEntry(w, r)
	if !ok {
		return
	}
	res, err := s.store.Push(r.Context(), d.WorkspaceID, store.PushOptions{EntryID: id, DeviceID: d.ID, Kind: "changes", Data: data})
	if err != nil {
		s.pushError(w, err)
		return
	}
	status := 201
	if !res.Created {
		status = 200
	}
	writeJSON(w, status, map[string]any{"seq": res.Seq, "head_seq": res.Head})
}

func (s *Server) snapshot(w http.ResponseWriter, r *http.Request, d *store.Device) {
	covers, err := strconv.ParseInt(r.URL.Query().Get("covers"), 10, 64)
	if err != nil || covers < 0 {
		writeErr(w, 400, "bad_request", "covers must be a number")
		return
	}
	id, data, ok := s.readEntry(w, r)
	if !ok {
		return
	}
	res, err := s.store.Push(r.Context(), d.WorkspaceID, store.PushOptions{EntryID: id, DeviceID: d.ID, Kind: "snapshot", CoversSeq: covers, Data: data})
	if err != nil {
		s.pushError(w, err)
		return
	}
	status := 201
	if !res.Created {
		status = 200
	}
	writeJSON(w, status, map[string]any{"seq": res.Seq, "head_seq": res.Head, "removed": res.Removed})
}

type entryJSON struct {
	Seq       int64  `json:"seq"`
	EntryID   string `json:"entry_id"`
	DeviceID  string `json:"device_id"`
	Kind      string `json:"kind"`
	CoversSeq int64  `json:"covers_seq"`
	CreatedAt int64  `json:"created_at"`
	Size      int64  `json:"size"`
	Data      []byte `json:"data"`
}

func (s *Server) pull(w http.ResponseWriter, r *http.Request, d *store.Device) {
	q := r.URL.Query()
	after, err := strconv.ParseInt(q.Get("after"), 10, 64)
	if q.Get("after") == "" {
		after, err = 0, nil
	}
	if err != nil || after < 0 {
		writeErr(w, 400, "bad_request", "after must be a number")
		return
	}
	limit := 100
	if v := q.Get("limit"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 {
			writeErr(w, 400, "bad_request", "limit must be a positive number")
			return
		}
		limit = n
	}
	if limit > s.cfg.MaxPull {
		limit = s.cfg.MaxPull
	}
	skip := d.ID
	if q.Get("own") == "1" {
		skip = ""
	}
	entries, next, head, more, err := s.store.Pull(r.Context(), d.WorkspaceID, after, limit, maxPullData, skip)
	if err != nil {
		s.internal(w, err)
		return
	}
	s.store.Ack(r.Context(), d.ID, after)
	out := make([]entryJSON, 0, len(entries))
	for _, e := range entries {
		out = append(out, entryJSON{e.Seq, e.EntryID, e.DeviceID, e.Kind, e.CoversSeq, e.CreatedAt, e.Size, e.Data})
	}
	writeJSON(w, 200, map[string]any{"entries": out, "next": next, "head_seq": head, "more": more})
}

func (s *Server) events(w http.ResponseWriter, r *http.Request, d *store.Device) {
	fl, ok := w.(http.Flusher)
	if !ok {
		writeErr(w, 500, "internal", "streaming not supported")
		return
	}
	ch, cancel := s.store.Subscribe(d.WorkspaceID)
	defer cancel()
	head, err := s.store.Head(r.Context(), d.WorkspaceID)
	if err != nil {
		s.internal(w, err)
		return
	}
	h := w.Header()
	h.Set("Content-Type", "text/event-stream")
	h.Set("Cache-Control", "no-cache")
	h.Set("X-Accel-Buffering", "no")
	w.WriteHeader(200)
	send := func(head int64) {
		fmt.Fprintf(w, "event: head\ndata: {\"head_seq\":%d}\n\n", head)
		fl.Flush()
	}
	send(head)
	tick := time.NewTicker(25 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-r.Context().Done():
			return
		case h := <-ch:
			send(h)
		case <-tick.C:
			fmt.Fprint(w, ": ping\n\n")
			fl.Flush()
		}
	}
}
