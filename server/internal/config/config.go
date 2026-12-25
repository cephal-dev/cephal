// Package config reads the server's settings from flags and the environment.
package config

import (
	"flag"
	"fmt"
	"os"
	"strconv"
	"time"
)

type Config struct {
	Addr          string
	DatabaseURL   string
	DataDir       string
	TLSCert       string
	TLSKey        string
	MaxEntryBytes int64
	MaxBlobBytes  int64
	QuotaBytes    int64 // default quota of a new workspace, 0 = none
	MaxPull       int
	TrustedProxy  string // address allowed to set X-Forwarded-For
	LogLevel      string
	InviteTTL     time.Duration
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func envInt(key string, def int64) int64 {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.ParseInt(v, 10, 64); err == nil {
			return n
		}
	}
	return def
}

// Register defines the flags on fs, defaulting to the environment.
func Register(fs *flag.FlagSet) *Config {
	c := &Config{}
	fs.StringVar(&c.Addr, "addr", env("CEPHAL_ADDR", ":8080"), "listen address")
	fs.StringVar(&c.DatabaseURL, "database-url", env("CEPHAL_DATABASE_URL", ""), "PostgreSQL URL, e.g. postgres://user:pass@host:5432/cephal")
	fs.StringVar(&c.DataDir, "data", env("CEPHAL_DATA", "./data"), "folder of the attachment files")
	fs.StringVar(&c.TLSCert, "tls-cert", env("CEPHAL_TLS_CERT", ""), "TLS certificate (leave empty behind a reverse proxy)")
	fs.StringVar(&c.TLSKey, "tls-key", env("CEPHAL_TLS_KEY", ""), "TLS key")
	fs.Int64Var(&c.MaxEntryBytes, "max-entry-bytes", envInt("CEPHAL_MAX_ENTRY_BYTES", 16<<20), "largest log entry")
	fs.Int64Var(&c.MaxBlobBytes, "max-blob-bytes", envInt("CEPHAL_MAX_BLOB_BYTES", 2<<30), "largest attachment file")
	fs.Int64Var(&c.QuotaBytes, "quota-bytes", envInt("CEPHAL_QUOTA_BYTES", 0), "quota of each new workspace (0 = none)")
	fs.IntVar(&c.MaxPull, "max-pull-entries", int(envInt("CEPHAL_MAX_PULL_ENTRIES", 200)), "most entries in one pull")
	fs.StringVar(&c.TrustedProxy, "trusted-proxy", env("CEPHAL_TRUSTED_PROXY", ""), "address of a reverse proxy whose X-Forwarded-For is trusted")
	fs.StringVar(&c.LogLevel, "log-level", env("CEPHAL_LOG_LEVEL", "info"), "debug, info, warn or error")
	fs.DurationVar(&c.InviteTTL, "invite-ttl", 24*time.Hour, "validity of an invite")
	return c
}

func (c *Config) Validate() error {
	if c.DatabaseURL == "" {
		return fmt.Errorf("no database: set --database-url or CEPHAL_DATABASE_URL")
	}
	if (c.TLSCert == "") != (c.TLSKey == "") {
		return fmt.Errorf("--tls-cert and --tls-key go together")
	}
	return nil
}
