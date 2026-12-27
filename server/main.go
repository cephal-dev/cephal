// Command cephal-server is the optional, self-hosted sync server of Cephal
// (docs/SERVER_DESIGN.md). It stores end-to-end encrypted changes and files.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/cephal-dev/cephal/server/internal/admin"
	"github.com/cephal-dev/cephal/server/internal/api"
	"github.com/cephal-dev/cephal/server/internal/blobs"
	"github.com/cephal-dev/cephal/server/internal/config"
	"github.com/cephal-dev/cephal/server/internal/store"
)

var version = "0.1.0"

const usage = `usage: cephal-server <command> [flags] [arguments]

commands:
  serve                       run the server
  workspace create <name>     make a workspace and print a first invite
  workspace list
  workspace delete <id> --yes
  invite <workspace id>       print a new invite
  device list <workspace id>
  device revoke <device id>
  check [--repair]            compare the database and the files
  version

Every command takes the flags of "serve" (--database-url, --data ...), also
readable from CEPHAL_* environment variables.`

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, usage)
		os.Exit(2)
	}
	cmd, args := os.Args[1], os.Args[2:]
	if cmd == "version" {
		fmt.Println("cephal-server", version)
		return
	}
	if cmd == "help" || cmd == "-h" || cmd == "--help" {
		fmt.Println(usage)
		return
	}
	if err := run(cmd, args); err != nil {
		fmt.Fprintln(os.Stderr, "cephal-server:", err)
		os.Exit(1)
	}
}

func newLogger(level string) *slog.Logger {
	var l slog.Level
	l.UnmarshalText([]byte(level))
	return slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: l}))
}

func run(cmd string, args []string) error {
	fs := flag.NewFlagSet(cmd, flag.ContinueOnError)
	cfg := config.Register(fs)
	repair := fs.Bool("repair", false, "check: remove stray files and rows without file")
	yes := fs.Bool("yes", false, "confirm a deletion")

	// Flags may come after the positional arguments: parse in rounds.
	var pos []string
	for {
		if err := fs.Parse(args); err != nil {
			return err
		}
		if fs.NArg() == 0 {
			break
		}
		pos = append(pos, fs.Arg(0))
		args = fs.Args()[1:]
	}
	if err := cfg.Validate(); err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	log := newLogger(cfg.LogLevel)

	st, err := store.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer st.Close()
	bl, err := blobs.New(cfg.DataDir)
	if err != nil {
		return err
	}
	ad := &admin.Admin{Store: st, Blobs: bl, Out: os.Stdout, InviteTTL: cfg.InviteTTL, Quota: cfg.QuotaBytes}
	need := func(n int, what string) error {
		if len(pos) < n {
			return fmt.Errorf("missing %s\n\n%s", what, usage)
		}
		return nil
	}

	switch cmd {
	case "serve":
		return serve(ctx, cfg, st, bl, log)
	case "workspace":
		if err := need(1, "subcommand"); err != nil {
			return err
		}
		switch pos[0] {
		case "create":
			name := "Cephal"
			if len(pos) > 1 {
				name = pos[1]
			}
			return ad.CreateWorkspace(ctx, name)
		case "list":
			return ad.ListWorkspaces(ctx)
		case "delete":
			if err := need(2, "workspace id"); err != nil {
				return err
			}
			if !*yes {
				return errors.New("this deletes the workspace's changes and files for good: add --yes")
			}
			return ad.DeleteWorkspace(ctx, pos[1])
		}
	case "invite":
		if err := need(1, "workspace id"); err != nil {
			return err
		}
		return ad.Invite(ctx, pos[0])
	case "device":
		if err := need(2, "subcommand and id"); err != nil {
			return err
		}
		switch pos[0] {
		case "list":
			return ad.ListDevices(ctx, pos[1])
		case "revoke":
			return ad.RevokeDevice(ctx, pos[1])
		}
	case "check":
		n, err := ad.Check(ctx, *repair)
		if err != nil {
			return err
		}
		if n > 0 && !*repair {
			return fmt.Errorf("%d problem(s); run with --repair to fix", n)
		}
		return nil
	}
	return fmt.Errorf("unknown command %q\n\n%s", cmd, usage)
}

func serve(ctx context.Context, cfg *config.Config, st *store.Store, bl *blobs.Store, log *slog.Logger) error {
	srv := api.New(cfg, st, bl, log, version)
	hs := &http.Server{
		Addr:              cfg.Addr,
		Handler:           srv.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       2 * time.Minute,
	}
	go housekeeping(ctx, st, bl, log)

	errc := make(chan error, 1)
	go func() {
		if cfg.TLSCert != "" {
			log.Info("listening with TLS", "addr", cfg.Addr)
			errc <- hs.ListenAndServeTLS(cfg.TLSCert, cfg.TLSKey)
		} else {
			log.Warn("listening without TLS: put a TLS reverse proxy in front for anything but a local test", "addr", cfg.Addr)
			errc <- hs.ListenAndServe()
		}
	}()
	select {
	case err := <-errc:
		return err
	case <-ctx.Done():
	}
	log.Info("shutting down")
	sctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	return hs.Shutdown(sctx)
}

func housekeeping(ctx context.Context, st *store.Store, bl *blobs.Store, log *slog.Logger) {
	run := func() {
		stale, err := st.Housekeeping(ctx, 7*24*time.Hour)
		if err != nil {
			log.Error("housekeeping", "error", err)
			return
		}
		for _, u := range stale {
			bl.DropPartial(u.WorkspaceID, u.Hash)
		}
	}
	run()
	t := time.NewTicker(time.Hour)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			run()
		}
	}
}
