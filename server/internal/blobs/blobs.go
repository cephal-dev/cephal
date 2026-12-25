// Package blobs stores the encrypted attachment files on disk
// (docs/SERVER_DESIGN.md §4, "Files on disk").
package blobs

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
)

var (
	hashRe = regexp.MustCompile(`^[0-9a-f]{64}$`)
	wsRe   = regexp.MustCompile(`^[0-9a-f]{32}$`)

	ErrBadName        = errors.New("bad name")
	ErrOffsetMismatch = errors.New("offset mismatch")
	ErrHashMismatch   = errors.New("hash mismatch")
)

// ValidHash says whether s is a SHA-256 in lowercase hexadecimal.
func ValidHash(s string) bool { return hashRe.MatchString(s) }

// Store is the filesystem blob store.
type Store struct{ root string }

func New(root string) (*Store, error) {
	for _, d := range []string{"blobs", "uploads"} {
		if err := os.MkdirAll(filepath.Join(root, d), 0o700); err != nil {
			return nil, err
		}
	}
	return &Store{root: root}, nil
}

func (s *Store) check(ws, hash string) error {
	if !wsRe.MatchString(ws) || !hashRe.MatchString(hash) {
		return ErrBadName
	}
	return nil
}

func (s *Store) path(ws, hash string) string {
	return filepath.Join(s.root, "blobs", ws, hash[:2], hash)
}

func (s *Store) partial(ws, hash string) string {
	return filepath.Join(s.root, "uploads", ws, hash)
}

// Stat returns the size of a complete blob.
func (s *Store) Stat(ws, hash string) (int64, error) {
	if err := s.check(ws, hash); err != nil {
		return 0, err
	}
	fi, err := os.Stat(s.path(ws, hash))
	if err != nil {
		return 0, err
	}
	return fi.Size(), nil
}

// Open opens a complete blob.
func (s *Store) Open(ws, hash string) (*os.File, error) {
	if err := s.check(ws, hash); err != nil {
		return nil, err
	}
	return os.Open(s.path(ws, hash))
}

// PartialSize is the number of bytes of an upload in progress (0 if none).
func (s *Store) PartialSize(ws, hash string) int64 {
	if s.check(ws, hash) != nil {
		return 0
	}
	fi, err := os.Stat(s.partial(ws, hash))
	if err != nil {
		return 0
	}
	return fi.Size()
}

// Append writes r at the end of the upload, which must hold exactly offset
// bytes. It returns the new size. At most max bytes are read: more is an error
// (io.ErrShortBuffer) and nothing of the extra is kept.
func (s *Store) Append(ws, hash string, offset int64, r io.Reader, max int64) (int64, error) {
	if err := s.check(ws, hash); err != nil {
		return 0, err
	}
	p := s.partial(ws, hash)
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return 0, err
	}
	if s.PartialSize(ws, hash) != offset {
		return 0, ErrOffsetMismatch
	}
	f, err := os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_APPEND, 0o600)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	n, err := io.Copy(f, io.LimitReader(r, max+1))
	if err == nil && n > max {
		f.Truncate(offset + max)
		return offset + max, io.ErrShortBuffer
	}
	if err != nil {
		// Keep what arrived: the device resumes from the new size.
		return offset + n, err
	}
	return offset + n, nil
}

// Finish checks the size and SHA-256 of the upload and moves it into place.
// On a mismatch the upload is removed.
func (s *Store) Finish(ws, hash string, length int64) error {
	if err := s.check(ws, hash); err != nil {
		return err
	}
	p := s.partial(ws, hash)
	f, err := os.Open(p)
	if err != nil {
		return err
	}
	h := sha256.New()
	n, err := io.Copy(h, f)
	f.Close()
	if err != nil {
		return err
	}
	if n != length || hex.EncodeToString(h.Sum(nil)) != hash {
		os.Remove(p)
		return ErrHashMismatch
	}
	dst := s.path(ws, hash)
	if err := os.MkdirAll(filepath.Dir(dst), 0o700); err != nil {
		return err
	}
	return os.Rename(p, dst)
}

// DropPartial removes an upload in progress.
func (s *Store) DropPartial(ws, hash string) {
	if s.check(ws, hash) == nil {
		os.Remove(s.partial(ws, hash))
	}
}

// Delete removes a complete blob.
func (s *Store) Delete(ws, hash string) error {
	if err := s.check(ws, hash); err != nil {
		return err
	}
	err := os.Remove(s.path(ws, hash))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

// DeleteWorkspace removes every file of a workspace.
func (s *Store) DeleteWorkspace(ws string) error {
	if !wsRe.MatchString(ws) {
		return ErrBadName
	}
	for _, d := range []string{"blobs", "uploads"} {
		if err := os.RemoveAll(filepath.Join(s.root, d, ws)); err != nil {
			return err
		}
	}
	return nil
}

// Walk lists the complete blobs on disk as workspace id and hash.
func (s *Store) Walk(fn func(ws, hash string) error) error {
	base := filepath.Join(s.root, "blobs")
	wss, err := os.ReadDir(base)
	if err != nil {
		return err
	}
	for _, w := range wss {
		if !w.IsDir() || !wsRe.MatchString(w.Name()) {
			continue
		}
		err := filepath.WalkDir(filepath.Join(base, w.Name()), func(p string, d os.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return err
			}
			if !hashRe.MatchString(d.Name()) {
				return fmt.Errorf("unexpected file %s", p)
			}
			return fn(w.Name(), d.Name())
		})
		if err != nil {
			return err
		}
	}
	return nil
}
