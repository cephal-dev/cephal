// Package admin holds the command-line commands that work on the server's
// data directly (docs/SERVER_DESIGN.md §7).
package admin

import (
	"context"
	"errors"
	"fmt"
	"io"
	"time"

	"github.com/cephal-dev/cephal/server/internal/blobs"
	"github.com/cephal-dev/cephal/server/internal/store"
)

type Admin struct {
	Store     *store.Store
	Blobs     *blobs.Store
	Out       io.Writer
	InviteTTL time.Duration
	Quota     int64
}

func (a *Admin) CreateWorkspace(ctx context.Context, name string) error {
	w, err := a.Store.CreateWorkspace(ctx, name, a.Quota)
	if err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "workspace %s (%s)\n", w.ID, w.Name)
	return a.Invite(ctx, w.ID)
}

func (a *Admin) Invite(ctx context.Context, workspaceID string) error {
	code, exp, err := a.Store.CreateInvite(ctx, workspaceID, "", a.InviteTTL)
	if errors.Is(err, store.ErrNotFound) {
		return fmt.Errorf("no workspace %s", workspaceID)
	}
	if err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "invite %s\nvalid until %s, usable once\n", code, time.UnixMilli(exp).Format(time.RFC3339))
	return nil
}

func (a *Admin) ListWorkspaces(ctx context.Context) error {
	list, err := a.Store.ListWorkspaces(ctx)
	if err != nil {
		return err
	}
	if len(list) == 0 {
		fmt.Fprintln(a.Out, "no workspace")
	}
	for _, w := range list {
		fmt.Fprintf(a.Out, "%s  %-20s  devices %d  entries %d (%s)  files %d (%s)  head %d\n",
			w.ID, w.Name, w.Devices, w.Entries, Bytes(w.EntryBytes), w.Blobs, Bytes(w.BlobBytes), w.HeadSeq)
	}
	return nil
}

func (a *Admin) DeleteWorkspace(ctx context.Context, id string) error {
	if err := a.Store.DeleteWorkspace(ctx, id); err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return fmt.Errorf("no workspace %s", id)
		}
		return err
	}
	if err := a.Blobs.DeleteWorkspace(id); err != nil {
		return err
	}
	fmt.Fprintln(a.Out, "deleted", id)
	return nil
}

func (a *Admin) ListDevices(ctx context.Context, workspaceID string) error {
	devs, err := a.Store.AllDevices(ctx, workspaceID)
	if err != nil {
		return err
	}
	for _, d := range devs {
		seen := "never"
		if d.LastSeenAt > 0 {
			seen = time.UnixMilli(d.LastSeenAt).Format(time.RFC3339)
		}
		fmt.Fprintf(a.Out, "%s  %-24s  %-8s  last seen %s  acked %d\n", d.ID, d.Name, d.Platform, seen, d.AckedSeq)
	}
	return nil
}

func (a *Admin) RevokeDevice(ctx context.Context, id string) error {
	if err := a.Store.RevokeDevice(ctx, "", id); err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return fmt.Errorf("no device %s", id)
		}
		return err
	}
	fmt.Fprintln(a.Out, "revoked", id)
	return nil
}

// Check compares the database with the files. With repair it removes the
// stray files and the rows without file. It returns the number of problems.
func (a *Admin) Check(ctx context.Context, repair bool) (int, error) {
	if err := a.Store.Check(ctx); err != nil {
		return 1, fmt.Errorf("database: %w", err)
	}
	problems := 0
	list, err := a.Store.ListWorkspaces(ctx)
	if err != nil {
		return 0, err
	}
	known := map[string]bool{}
	for _, w := range list {
		bl, err := a.Store.AllBlobs(ctx, w.ID)
		if err != nil {
			return problems, err
		}
		for _, b := range bl {
			known[w.ID+"/"+b.Hash] = true
			size, err := a.Blobs.Stat(w.ID, b.Hash)
			if err != nil || size != b.Size {
				problems++
				fmt.Fprintf(a.Out, "missing or wrong file: %s/%s\n", w.ID, b.Hash)
				if repair {
					a.Blobs.Delete(w.ID, b.Hash)
					a.Store.DeleteBlob(ctx, w.ID, b.Hash)
				}
			}
		}
	}
	err = a.Blobs.Walk(func(ws, hash string) error {
		if !known[ws+"/"+hash] {
			problems++
			fmt.Fprintf(a.Out, "stray file: %s/%s\n", ws, hash)
			if repair {
				return a.Blobs.Delete(ws, hash)
			}
		}
		return nil
	})
	if err != nil {
		return problems, err
	}
	if problems == 0 {
		fmt.Fprintln(a.Out, "ok")
	}
	return problems, nil
}

func Bytes(n int64) string {
	const u = 1024
	if n < u {
		return fmt.Sprintf("%d B", n)
	}
	div, exp := int64(u), 0
	for m := n / u; m >= u; m /= u {
		div *= u
		exp++
	}
	return fmt.Sprintf("%.1f %ciB", float64(n)/float64(div), "KMGTPE"[exp])
}
