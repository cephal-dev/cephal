package api

import (
	"errors"
	"io"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/cephal-dev/cephal/server/internal/blobs"
	"github.com/cephal-dev/cephal/server/internal/store"
)

func (s *Server) lockUpload(ws, hash string) func() {
	v, _ := s.uploadLocks.LoadOrStore(ws+"/"+hash, &sync.Mutex{})
	m := v.(*sync.Mutex)
	m.Lock()
	return func() { m.Unlock() }
}

func hashParam(w http.ResponseWriter, r *http.Request) (string, bool) {
	h := r.PathValue("hash")
	if !blobs.ValidHash(h) {
		writeErr(w, 400, "bad_request", "the hash must be 64 lowercase hexadecimal digits")
		return "", false
	}
	return h, true
}

func (s *Server) blobsMissing(w http.ResponseWriter, r *http.Request, d *store.Device) {
	var req struct {
		Hashes []string `json:"hashes"`
	}
	if !readJSON(w, r, maxJSONBody, &req) {
		return
	}
	if len(req.Hashes) > 1000 {
		writeErr(w, 400, "bad_request", "at most 1000 hashes")
		return
	}
	for _, h := range req.Hashes {
		if !blobs.ValidHash(h) {
			writeErr(w, 400, "bad_request", "invalid hash")
			return
		}
	}
	missing, err := s.store.MissingBlobs(r.Context(), d.WorkspaceID, req.Hashes)
	if err != nil {
		s.internal(w, err)
		return
	}
	writeJSON(w, 200, map[string]any{"missing": missing})
}

func (s *Server) blobHead(w http.ResponseWriter, r *http.Request, d *store.Device) {
	hash, ok := hashParam(w, r)
	if !ok {
		return
	}
	size, found, err := s.store.BlobSize(r.Context(), d.WorkspaceID, hash)
	if err != nil {
		s.internal(w, err)
		return
	}
	if found {
		w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
		w.WriteHeader(200)
		return
	}
	w.Header().Set("Upload-Offset", strconv.FormatInt(s.blobs.PartialSize(d.WorkspaceID, hash), 10))
	if u, ok, _ := s.store.GetUpload(r.Context(), d.WorkspaceID, hash); ok {
		w.Header().Set("Upload-Length", strconv.FormatInt(u.Length, 10))
	}
	w.WriteHeader(404)
}

func (s *Server) blobPut(w http.ResponseWriter, r *http.Request, d *store.Device) {
	hash, ok := hashParam(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	ws := d.WorkspaceID
	unlock := s.lockUpload(ws, hash)
	defer unlock()

	if _, found, err := s.store.BlobSize(ctx, ws, hash); err != nil {
		s.internal(w, err)
		return
	} else if found {
		io.Copy(io.Discard, io.LimitReader(r.Body, 1<<20))
		w.WriteHeader(200)
		return
	}

	offset := int64(0)
	if v := r.Header.Get("Upload-Offset"); v != "" {
		n, err := strconv.ParseInt(v, 10, 64)
		if err != nil || n < 0 {
			writeErr(w, 400, "bad_request", "invalid Upload-Offset")
			return
		}
		offset = n
	}
	declared := int64(-1)
	if v := r.Header.Get("Upload-Length"); v != "" {
		n, err := strconv.ParseInt(v, 10, 64)
		if err != nil || n <= 0 {
			writeErr(w, 400, "bad_request", "invalid Upload-Length")
			return
		}
		declared = n
	}

	up, exists, err := s.store.GetUpload(ctx, ws, hash)
	if err != nil {
		s.internal(w, err)
		return
	}
	if exists && declared > 0 && declared != up.Length {
		writeErr(w, 400, "bad_request", "Upload-Length differs from the first piece")
		return
	}
	if !exists {
		if declared <= 0 {
			writeErr(w, 400, "bad_request", "Upload-Length is required with the first piece")
			return
		}
		if offset != 0 {
			w.Header().Set("Upload-Offset", "0")
			writeErr(w, 409, "offset_mismatch", "the upload starts at 0")
			return
		}
		if declared > s.cfg.MaxBlobBytes {
			writeErr(w, 413, "blob_too_large", "the file is over the size limit")
			return
		}
		if ws, err := s.store.GetWorkspace(ctx, ws); err == nil && ws.QuotaBytes > 0 {
			if used, err := s.store.UsedBytes(ctx, ws.ID); err == nil && used+declared > ws.QuotaBytes {
				writeErr(w, 507, "quota_exceeded", "the workspace quota is reached")
				return
			}
		}
		s.blobs.DropPartial(ws, hash) // a stray file with no upload row
		if err := s.store.StartUpload(ctx, ws, hash, declared); err != nil {
			s.internal(w, err)
			return
		}
		up.Length = declared
	}
	if offset > up.Length {
		writeErr(w, 400, "bad_request", "offset is past the end")
		return
	}

	size, err := s.blobs.Append(ws, hash, offset, r.Body, up.Length-offset)
	switch {
	case errors.Is(err, blobs.ErrOffsetMismatch):
		w.Header().Set("Upload-Offset", strconv.FormatInt(s.blobs.PartialSize(ws, hash), 10))
		writeErr(w, 409, "offset_mismatch", "the upload is at another offset")
		return
	case errors.Is(err, io.ErrShortBuffer):
		writeErr(w, 413, "blob_too_large", "more bytes than announced")
		return
	case err != nil:
		// The connection was cut or the disk failed: what arrived is kept.
		s.store.TouchUpload(ctx, ws, hash)
		s.log.Warn("blob upload interrupted", "error", err)
		return
	}
	if size < up.Length {
		s.store.TouchUpload(ctx, ws, hash)
		w.Header().Set("Upload-Offset", strconv.FormatInt(size, 10))
		w.WriteHeader(204)
		return
	}
	if err := s.blobs.Finish(ws, hash, up.Length); err != nil {
		if errors.Is(err, blobs.ErrHashMismatch) {
			s.store.DropUpload(ctx, ws, hash)
			writeErr(w, 422, "hash_mismatch", "the bytes do not match the hash")
			return
		}
		s.internal(w, err)
		return
	}
	if _, err := s.store.AddBlob(ctx, ws, hash, up.Length); err != nil {
		s.internal(w, err)
		return
	}
	w.Header().Set("Upload-Offset", strconv.FormatInt(up.Length, 10))
	w.WriteHeader(201)
}

func (s *Server) blobGet(w http.ResponseWriter, r *http.Request, d *store.Device) {
	hash, ok := hashParam(w, r)
	if !ok {
		return
	}
	if _, found, err := s.store.BlobSize(r.Context(), d.WorkspaceID, hash); err != nil {
		s.internal(w, err)
		return
	} else if !found {
		writeErr(w, 404, "not_found", "no such blob")
		return
	}
	f, err := s.blobs.Open(d.WorkspaceID, hash)
	if err != nil {
		writeErr(w, 404, "not_found", "no such blob")
		return
	}
	defer f.Close()
	h := w.Header()
	h.Set("Content-Type", "application/octet-stream")
	h.Set("ETag", `"`+hash+`"`)
	h.Set("Cache-Control", "private, immutable")
	http.ServeContent(w, r, "", time.Time{}, f)
}

func (s *Server) blobsSweep(w http.ResponseWriter, r *http.Request, d *store.Device) {
	var req struct {
		Keep        []string `json:"keep"`
		OlderThanMs int64    `json:"older_than_ms"`
	}
	if !readJSON(w, r, 64<<20, &req) {
		return
	}
	grace := 7 * 24 * time.Hour
	if req.OlderThanMs > 0 {
		grace = time.Duration(req.OlderThanMs) * time.Millisecond
	}
	if grace < 24*time.Hour {
		grace = 24 * time.Hour
	}
	keep := make(map[string]bool, len(req.Keep))
	for _, h := range req.Keep {
		if !blobs.ValidHash(h) {
			writeErr(w, 400, "bad_request", "invalid hash in keep")
			return
		}
		keep[h] = true
	}
	cands, err := s.store.SweepCandidates(r.Context(), d.WorkspaceID, keep, grace)
	if err != nil {
		s.internal(w, err)
		return
	}
	var deleted, freed int64
	for _, b := range cands {
		if err := s.blobs.Delete(d.WorkspaceID, b.Hash); err != nil {
			s.log.Warn("cannot delete blob file", "error", err)
			continue
		}
		if err := s.store.DeleteBlob(r.Context(), d.WorkspaceID, b.Hash); err != nil {
			s.internal(w, err)
			return
		}
		deleted++
		freed += b.Size
	}
	writeJSON(w, 200, map[string]any{"deleted": deleted, "freed_bytes": freed})
}
