# Cephal sync server

The optional, self-hosted server of Cephal (FR-12.8). It keeps an always-on, **end-to-end encrypted** copy of a workspace's changes and attachments so that devices can sync over the internet. It cannot read your notes. Design: [`docs/SERVER_DESIGN.md`](../docs/SERVER_DESIGN.md).

> The app does not use it yet: this is the server half. You can try it with `curl`.

## Run it

You need PostgreSQL 14+. With Docker, from this folder:

```bash
echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)" > .env
# put your domain in Caddyfile, then
docker compose up -d
docker compose run --rm cephal workspace create "My notes"   # prints an invite
```

Without Docker:

```bash
export CEPHAL_DATABASE_URL='postgres://user:pass@localhost:5432/cephal'
go build -o cephal-server .
./cephal-server workspace create "My notes"
./cephal-server serve --addr :8080 --data ./data
```

Put it behind a TLS reverse proxy (the Caddyfile does it), or give `--tls-cert` and `--tls-key`.

## Commands

`serve`, `workspace create|list|delete`, `invite <workspace>`, `device list|revoke`, `check [--repair]`, `version`. Settings are flags or `CEPHAL_*` variables (`--help`).

## Try it

```bash
curl localhost:8080/v1/info
curl -XPOST localhost:8080/v1/enroll -d '{"invite":"<invite>","name":"laptop","platform":"linux"}'   # gives a token
curl -XPOST localhost:8080/v1/changes -H "Authorization: Bearer <token>" -H 'X-Cephal-Entry-Id: entry-00000001' --data-binary 'opaque bytes'
curl "localhost:8080/v1/changes?after=0&own=1" -H "Authorization: Bearer <token>"
```

## Backup

Back up the PostgreSQL database (`pg_dump`) **then** the files folder (`--data`, only ever gains files).

## Tests

```bash
CEPHAL_TEST_DATABASE_URL='postgres://postgres:pass@localhost:5432/postgres' go test -race ./...
```

They create and drop their own databases, and are skipped when the variable is not set.
