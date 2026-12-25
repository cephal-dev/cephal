# Sync server design (FR-12.8)

Status: **accepted**, 2026-12-25 (the database is PostgreSQL, decided with the user the same day, §10). Implemented in `server/` (steps in §13). The app is **not changed** by this document or by the first implementation: §11 says what the app will have to do later.

The local peer-to-peer sync (`docs/SYNC_DESIGN.md`) stays as it is. The server adds a second way to sync, over the internet: an always-on place where a user's devices leave their changes and pick up the others', even when two devices are never awake on the same network at the same time. The server is **optional** and **self-hosted**: the app never depends on it (FR-12.8, local-first).

## 1. Goals and limits

- One small static program plus a **PostgreSQL** database and a folder for the files: `docker compose up` starts both. The database is the one serious piece of state, so it gets the tools an operator already knows (`pg_dump`, replication, monitoring, managed hosting).
- **The server cannot read the notes.** Changes and files are encrypted by the devices with a key the server never sees (§3). A stolen server or backup shows sizes and times, not content.
- The server is **dumb on purpose**: it stores, orders and serves opaque entries and files. It does not know blocks, stamps or CRDTs. So a change of the sync data model (`SYNC_DESIGN.md`) never requires a server upgrade, and the merge rules exist in one place only, the app.
- It accepts the sync of the app **as it is**: the app already produces self-contained batches of changes that merge idempotently, in any order, any number of times (`SYNC_DESIGN.md` §7.4). The server only has to carry them (§11).
- Offline-first stays true: a device pushes and pulls when it can, and a cut connection loses nothing (every request is idempotent).
- Single user first (the product is personal), but one server can hold **several independent workspaces** (a family, a second account), each with its own devices and key.

Not goals: real-time co-editing, sharing a workspace between people with different rights, searching on the server, a web client, server-side merge, high availability or horizontal scaling. A single server process on one PostgreSQL is enough for the size of a personal workspace (benchmarks: 50 000 notes). Writers of one workspace are serialised by a row lock, so a second process on the same database would also be correct.

### Why a log and not a "server peer"

Two designs were considered.

1. **The server as a peer** that speaks the Noise sync protocol, holds a full copy of the workspace and answers "what do you lack?" with a version vector. It would have to understand stamps, tombstones and CRDT states, so it could not be end-to-end encrypted, and every change of the merge rules would change the server.
2. **The server as an ordered log** (chosen). Each device appends opaque, encrypted entries; each device reads the entries after the last one it has seen. The log gives a total order that is only a delivery order: merging stays in the app and does not depend on it.

A log grows. §6 solves that with **snapshots**: a device uploads a whole-workspace entry and the entries it covers are deleted.

## 2. Vocabulary

- **Workspace:** one user's data. It has an id, a name, devices, a log and files.
- **Device:** an installation of the app enrolled in a workspace. It has an id and a secret token.
- **Entry:** one opaque encrypted message in the log, at most a few MB (the app's batches are about 500 rows). It has a `seq`, a number given by the server, 1, 2, 3… with no gap inside a workspace.
- **Snapshot:** an entry that stands for every entry up to a `seq` it covers.
- **Blob:** an encrypted attachment file, named by the SHA-256 of its stored bytes.
- **Invite:** a one-time, expiring code that lets a new device join a workspace.

## 3. Security model

### 3.1 Transport

The server speaks plain HTTP and is meant to sit behind a reverse proxy that does TLS (Caddy, nginx, Traefik): a `docker-compose.yml` with Caddy is provided. It can also serve TLS itself (`--tls-cert`, `--tls-key`). Running without TLS is allowed for a local test and logged as a warning. The app will refuse `http://` URLs except for `localhost` and private addresses.

### 3.2 Authentication

- A device authenticates with `Authorization: Bearer <token>`. The token is 32 random bytes in base64url, made by the server at enrolment and shown once. The server keeps only its SHA-256 (the token has full entropy, so no slow hash is needed). A device is revoked by deleting its row: its token stops working at once.
- **Enrolment** has two ways, both a one-time `invite`:
  - the admin makes the first invite from the command line (`cephal-server invite`), on the machine that runs the server. There is no remote administration and no default password;
  - a device already enrolled makes an invite for the next (`POST /v1/invites`), which the new device receives out of band (a QR code or code on the screen, the same way the local pairing works, `SYNC_DESIGN.md` §7.2). That invite travels together with the workspace key, which the server never sees (§3.3).
- An invite is 16 random bytes, valid 24 hours by default, usable once. Enrolment is rate limited per address.
- Everything else (reading a log, a blob, the list of devices) needs a valid token, and a token only opens **its own** workspace. There is no endpoint that lists workspaces.

### 3.3 End-to-end encryption

The server does not take part and does not check it, so this section is the contract with the app:

- The workspace has a **workspace key** (32 random bytes) made by the first device. Other devices get it **with the invite**, inside the pairing exchange; it never goes to the server.
- An entry's bytes are `nonce || ChaCha20-Poly1305(key, nonce, plaintext, aad)` with a fresh random 24-byte nonce (XChaCha20-Poly1305), and `aad` = workspace id, entry id, kind. A blob is encrypted the same way, in chunks (`STREAM`-like, chunk of 64 KB with a counter in the nonce) so a big file is not held in memory.
- The server therefore learns: the number and size of entries and files, the times, which device pushed, and the IP addresses. It does not learn titles, text, structure or file names. This is stated in `PRIVACY.md` when the app uses it.
- Losing the workspace key means losing the server copy: the devices still hold the data and can start a new workspace. There is no key escrow in v1.

### 3.4 Other protections

- Bodies are limited (`max_entry_bytes`, `max_blob_bytes`, JSON bodies 1 MB) and the request headers' size and time are limited too.
- A blob is verified against its name (the SHA-256) before it exists. An entry or a blob is never executed or parsed.
- Paths on disk are made from hexadecimal ids the server checked, never from client text.
- Per-workspace quota (`quota_bytes`, 0 = none): a push over the quota gets `507`.

## 4. Data model

PostgreSQL 14 or later, through the `pgx` driver (`database/sql`). The schema is made at start-up by numbered, additive migrations run in one transaction under an advisory lock (`meta.schema_version`), so two processes starting together do not clash. The code reaches the database through the `store` package only, one type with the operations of §5, so handlers never write SQL.

Appending to a workspace's log is one transaction that locks the `workspace` row (`SELECT … FOR UPDATE`), reads `head_seq`, inserts the entry with `seq = head_seq + 1` and updates `head_seq`: `seq` has no gap and no two entries share one, whatever the number of writers. Taking an invite is `DELETE … RETURNING`, so two devices racing with the same code cannot both get it.

```sql
CREATE TABLE workspace (
  id          TEXT PRIMARY KEY,           -- 16 random bytes, hex
  name        TEXT NOT NULL,
  created_at  BIGINT NOT NULL,           -- unix milliseconds
  head_seq    BIGINT NOT NULL DEFAULT 0, -- last seq given
  quota_bytes BIGINT NOT NULL DEFAULT 0
);

CREATE TABLE device (
  id           TEXT PRIMARY KEY,          -- 8 random bytes, hex, given by the server
  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
  name         TEXT NOT NULL,
  platform     TEXT NOT NULL,
  client_id    TEXT NOT NULL,             -- the app's own device id (sync_peer.peer_id), informative
  token_hash   BYTEA NOT NULL UNIQUE,      -- SHA-256 of the token
  created_at   BIGINT NOT NULL,
  last_seen_at BIGINT,
  last_ip      TEXT,
  acked_seq    BIGINT NOT NULL DEFAULT 0 -- highest seq this device asked after
);

CREATE TABLE invite (
  code_hash    BYTEA PRIMARY KEY,          -- SHA-256 of the code
  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
  created_by   TEXT,                      -- device id, NULL when made by the admin
  expires_at   BIGINT NOT NULL
);

CREATE TABLE entry (
  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
  seq          BIGINT NOT NULL,
  entry_id     TEXT NOT NULL,             -- chosen by the device (UUID): makes a push idempotent
  device_id    TEXT NOT NULL,
  kind         TEXT NOT NULL,             -- 'changes' | 'snapshot'
  covers_seq   BIGINT NOT NULL DEFAULT 0,-- snapshot only
  created_at   BIGINT NOT NULL,
  size         BIGINT NOT NULL,
  data         BYTEA NOT NULL,
  PRIMARY KEY (workspace_id, seq),
  UNIQUE (workspace_id, entry_id)
);

CREATE TABLE blob (
  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
  hash         TEXT NOT NULL,             -- SHA-256 hex of the stored (encrypted) bytes
  size         BIGINT NOT NULL,
  created_at   BIGINT NOT NULL,
  PRIMARY KEY (workspace_id, hash)
);

CREATE TABLE upload (                     -- a blob being sent in several requests
  workspace_id TEXT NOT NULL REFERENCES workspace(id) ON DELETE CASCADE,
  hash         TEXT NOT NULL,
  length       BIGINT NOT NULL,          -- announced size
  created_at   BIGINT NOT NULL,
  updated_at   BIGINT NOT NULL,
  PRIMARY KEY (workspace_id, hash)
);

CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);  -- schema_version
```

Migrations are numbered and additive, applied at start-up in one transaction each (`meta.schema_version`).

### Files on disk

```
<data>/blobs/<workspace id>/<hash[0:2]>/<hash>           complete blobs
<data>/uploads/<workspace id>/<hash>                    partial blobs
```

Behind the `BlobStore` interface (`Put` through a writer, `Open`, `Stat`, `Delete`), so an S3-compatible store can be added later. A file is written under `uploads/`, hashed while it is written, and renamed into `blobs/` once its hash and size match: a blob that exists is complete.

## 5. API

Base path `/v1`. JSON requests and answers except entry and blob bodies, which are raw bytes. Every answer carries `X-Cephal-Protocol: 1`. Errors are `{"error": {"code": "...", "message": "..."}}` with a stable `code`. Times are unix milliseconds.

| Method and path | Auth | What |
|---|---|---|
| `GET /healthz` | no | `200 ok` when the database answers, for the container's health check |
| `GET /v1/info` | no | server version, protocol, limits |
| `POST /v1/enroll` | invite | a device joins a workspace, gets its token |
| `GET /v1/workspace` | yes | the workspace's name, head seq, sizes, quota |
| `GET /v1/devices` | yes | the devices of the workspace |
| `PATCH /v1/devices/{id}` | yes | rename a device (`{"name"}`) |
| `DELETE /v1/devices/{id}` | yes | revoke a device (also this one: "sign out") |
| `POST /v1/invites` | yes | make an invite for another device |
| `POST /v1/changes` | yes | append an entry to the log |
| `GET /v1/changes?after=N&limit=M` | yes | entries after `N` |
| `GET /v1/events` | yes | Server-Sent Events: the log has a new head |
| `POST /v1/snapshot` | yes | append a snapshot and delete what it covers |
| `POST /v1/blobs/missing` | yes | which of these hashes are not stored |
| `HEAD /v1/blobs/{hash}` | yes | does it exist, or how much of it arrived |
| `PUT /v1/blobs/{hash}` | yes | send a blob, whole or by pieces |
| `GET /v1/blobs/{hash}` | yes | read a blob (`Range` supported) |
| `POST /v1/blobs/sweep` | yes | delete the blobs a snapshot no longer uses |

### 5.1 `GET /v1/info`

```json
{"name":"cephal-server","version":"0.1.0","protocol":1,
 "limits":{"max_entry_bytes":16777216,"max_blob_bytes":2147483648,"max_pull_entries":200}}
```

The app calls it when the user types the server's address, to check the address is a Cephal server and speaks a protocol it knows.

### 5.2 `POST /v1/enroll`

Request: `{"invite":"<code>","name":"Simon's phone","platform":"android","client_id":"a1b2c3d4e5f60718"}`

Answer `201`: `{"workspace_id":"…","workspace_name":"…","device_id":"…","token":"…","head_seq":42}`

The invite is consumed in the same transaction. Errors: `invalid_invite` (unknown, used or expired, all the same answer), `rate_limited`.

### 5.3 The log

**Push:** `POST /v1/changes`, body = the encrypted bytes, `Content-Type: application/octet-stream`, headers:

- `X-Cephal-Entry-Id`: a UUID chosen by the device. A second push of the same id returns the first answer (`200` instead of `201`) and stores nothing: a retry after a cut connection is safe.
- `X-Cephal-Kind`: `changes` (default).

Answer `201`: `{"seq":43,"head_seq":43}`. Errors: `entry_too_large` (413), `quota_exceeded` (507).

**Pull:** `GET /v1/changes?after=42&limit=100`

```json
{"entries":[{"seq":43,"entry_id":"…","device_id":"…","kind":"changes","covers_seq":0,
             "created_at":1766700000000,"size":1234,"data":"<base64>"}],
 "head_seq":50,"more":true}
```

Entries come in `seq` order. The number is capped by `limit` (default 100, at most `max_pull_entries`) and by a total of 8 MB of data (always at least one entry). `more` says to ask again with `after` = the last `seq`. The device that pulls is recorded (`last_seen_at`, `last_ip`, `acked_seq`). A device does not receive its own entries unless it asks with `own=1` (the app can skip them, it already has them; a new install that restores a workspace needs them).

**Wake-up:** `GET /v1/events` is a Server-Sent Events stream. The server sends `event: head` with `data: {"head_seq":51}` when the head changes (and once at connection), and a comment line `: ping` every 25 s so proxies keep the connection. It carries no data: the device then pulls. The app keeps it while in the foreground; in the background it polls, as `SYNC_DESIGN.md` §7.4 does for local sync. A client that cannot stream can ignore it and poll `GET /v1/changes`.

### 5.4 Snapshot

`POST /v1/snapshot?covers=N`, body = encrypted bytes, same headers as a push. `N` is the `head_seq` the device had **fully applied** when it built the snapshot, and it must be at most the current head. In one transaction the server appends the snapshot as a new entry (`kind = snapshot`, `covers_seq = N`) and deletes every entry with `seq <= N` (including older snapshots). Answer `201` with the new `seq` and the number of entries removed.

Because merging is idempotent and the snapshot holds everything up to `N`, a device whose cursor is anywhere below `N` pulls the rest and the snapshot, merges them, and ends in the same state. A device whose cursor is above `N` has nothing to redo.

When the device should make one is the app's decision (§6). The server only enforces `covers <= head`.

### 5.5 Blobs

- `POST /v1/blobs/missing` with `{"hashes":["…"]}` (up to 1000) answers `{"missing":["…"]}`.
- `HEAD /v1/blobs/{hash}`: `200` with `Content-Length` when complete; `404` with `Upload-Offset: n` when `n` bytes of an upload are stored (0 when nothing).
- `PUT /v1/blobs/{hash}`: the body is **the next bytes** of the blob. Headers: `Upload-Offset` (where this piece starts, default 0), `Upload-Length` (the total size, required with the first piece). The offset must equal the bytes already stored (else `409 offset_mismatch` with `Upload-Offset: n`, and the device resumes from `n`). When the total is reached the server checks that the SHA-256 equals `{hash}`; if not, it drops the upload (`422 hash_mismatch`). `204` with `Upload-Offset` for a piece, `201` when the blob is complete, `200` if it already existed. A small file is a single `PUT`. An upload untouched for 7 days is removed.
- `GET /v1/blobs/{hash}`: the bytes, with `Content-Length`, `ETag: "<hash>"`, `Cache-Control: private, immutable`, and `Range` / `If-Range` handled (`206`), so a device resumes a download.
- `POST /v1/blobs/sweep` with `{"keep":["…"],"older_than_ms":604800000}`: deletes the workspace's blobs that are not in `keep` and are older than the grace period (default 7 days, minimum 1 day). A device sends it after making a snapshot, with the hashes of the files its live and trashed blocks use. The grace period protects a file another device has uploaded but whose block it has not pushed yet. Answers `{"deleted":3,"freed_bytes":123456}`.

### 5.6 Devices and invites

`GET /v1/devices` → `[{"id","name","platform","client_id","created_at","last_seen_at","acked_seq","current":true}]` (never a token, an address of another device or a hash). `DELETE /v1/devices/{id}` removes the device, and so its token. `POST /v1/invites` → `{"invite":"<code>","expires_at":…}`.

### 5.7 Errors

`400 bad_request`, `401 unauthorized`, `404 not_found`, `409 offset_mismatch`, `413 entry_too_large` / `blob_too_large`, `422 hash_mismatch`, `429 rate_limited`, `507 quota_exceeded`, `500 internal`. A `401` is the same for an unknown, a revoked and a malformed token. The app treats it as "this device was removed from the server" and says so (FR-12.7).

## 6. Compaction

Without it the log only grows. The rules, decided by the app, applied by `POST /v1/snapshot`:

- A device makes a snapshot when the log passes a number of entries or bytes it sees in `GET /v1/workspace` (suggested: 500 entries or 32 MB), and it is the only one asked: the one with the smallest `device_id` among those seen in the last 30 days, so that two do not race (if two do, both are correct: the later one covers the earlier one).
- A snapshot costs one whole workspace upload. For a very large workspace the app may make it less often.
- The server never decides and never reads. As a safety, `max_entries` and `max_log_bytes` per workspace can be set: past them a push gets `507 compaction_required` so that the user sees it, rather than the disk filling quietly.
- A device that has been away for months finds the snapshot and the later entries, and does a normal merge: this is the "behind the garbage collection" case of `SYNC_DESIGN.md` §7.4, with no special path.

## 7. Operation

- **Configuration** by flags, each with an environment variable (`CEPHAL_*`): `--database-url` (required), `--addr :8080`, `--data ./data` (the files), `--tls-cert`, `--tls-key`, `--max-entry-bytes`, `--max-blob-bytes`, `--quota-bytes`, `--trusted-proxy` (read the client address from `X-Forwarded-For`, only from that proxy), `--log-level`.
- **Commands** (`cephal-server <command>`), run on the server's machine against its data folder:
  - `serve`: run the server;
  - `workspace create <name>`: make a workspace and print a first invite;
  - `workspace list`, `workspace delete <id>` (with `--yes`);
  - `invite <workspace id>`: print a new invite;
  - `device list <workspace id>`, `device revoke <device id>`;
  - `check`: verify the database and that every blob row has its file and every file its row; `--repair` removes the stray ones;
  - `version`.
- **Backup:** the state is the PostgreSQL database (`pg_dump`, or the provider's snapshots) and the files folder, which only ever gains files (copy it with any tool, e.g. `rsync`). Back up the files after the database: a file with no row is removed by `check --repair`, a row with no file is reported.
- **Logs** are lines on standard error (`log/slog`, text or JSON): method, path, status, duration, device id. Never a token, an invite, a body or a name of a note (the server has none).
- **Housekeeping**, in the background every hour: expired invites and old uploads (PostgreSQL's own autovacuum does the rest).
- **Shutdown** on `SIGTERM`: stops accepting, lets the requests finish (30 s), closes the database.
- **Packaging:** a `Dockerfile` (static binary in a `scratch`-like image, a volume on `/data`, a non-root user, a health check on `/healthz`) and a `docker-compose.yml` with Caddy for automatic HTTPS.
- **Limits:** the files folder is local to the server, so several processes need it on shared storage (or the S3 store of step 2). The in-process wake-ups of `/v1/events` only reach the clients of that process.

## 8. Package layout (`server/`)

```
server/
  main.go                  commands and flags
  go.mod                   github.com/cephal-dev/cephal/server
  internal/config/         flags, environment
  internal/store/          the PostgreSQL store and its migrations
  internal/blobs/          the filesystem blob store
  internal/auth/           tokens, invites, rate limiter
  internal/api/            handlers, middleware, errors, SSE hub
  internal/admin/          the command-line commands
  internal/testdb/         a throwaway database for the tests
  Dockerfile  docker-compose.yml  Caddyfile  README.md
```

The old Gin skeleton (`router.go`, `handlers/notes.go`, `models/`) is removed: it was a plain notes CRUD that does not fit a client-side encrypted sync. The router uses the standard library (`net/http` with Go 1.22's method patterns), so the dependency list is the PostgreSQL driver and nothing else.

## 9. Tests

- **Store:** each operation on a throwaway PostgreSQL database (`CEPHAL_TEST_DATABASE_URL`, tests are skipped without it; CI starts a service container): enrolment consumes the invite once (also under concurrent calls), a push is idempotent, `seq` has no gap under concurrent pushes, a snapshot deletes what it covers and only that, a deleted workspace removes everything.
- **API**, with `httptest` and a real store: every route, with and without a token, a token of another workspace, a revoked token; limits; `Range`; the SSE stream.
- **Blobs:** a whole upload, an upload by pieces, a cut and resumed one, a wrong offset, a wrong hash, a path-like hash refused, a sweep that keeps recent files.
- **A whole scenario:** two simulated devices push, pull, snapshot, and a third that joins late ends with the same set of entries' content.
- **Race detector** (`go test -race`) in CI.

## 10. Decisions taken

1. **Opaque log, not a server peer** (§1): end-to-end encryption and a server that never needs to change with the sync model.
2. **PostgreSQL**, not SQLite (the user's call, 2026-12-25: this is a server that holds the only always-on copy of a person's notes, so it gets a real database). SQLite was the first draft for its zero set-up; `docker compose` makes PostgreSQL as easy, and it brings concurrent writers, standard backups and replication.
3. **Bearer tokens from one-time invites**, not accounts and passwords: a personal tool should not store a password and does not need a sign-up flow.
4. **Standard library router:** the Gin skeleton is dropped.
5. **TLS by a reverse proxy by default,** built-in TLS as an option.

To decide with the user later: a hosted offer (no, this is self-hosted only); push notifications to wake a phone (would need a relay through Apple and Google, which sees only "something changed"; out of scope); whether the workspace key can be recovered from a recovery phrase shown at creation (suggested for the app, not the server).

## 11. What the app will do (later, not part of this work)

Written here so the server's shape is checked against the app, not as a promise of its design.

- A setting "Sync server": the address, "Connect" (enrol with an invite, the first device makes the workspace key and an invite through `cephal-server workspace create`), the server shown next to the paired devices in "Devices and sync" with its last sync and error (FR-12.7).
- A push is `SyncChanges.collect` for the **server's version vector** (kept in `sync_peer` like a device, with its cursor), cut in `Wire.batches`, each batch encrypted and sent as an entry. A pull applies each entry through `SyncApplier.apply`, in `seq` order, then advances the cursor. Both run in the same session logic as a device, with the server as a peer that is always there, and never block the editor.
- Attachments: the files of live blocks the server lacks are sent with `blobs/missing` and `PUT`, in the order of `SYNC_DESIGN.md` §7.6; a file the device lacks is read with `GET`. The reference-to-hash link travels inside the encrypted changes.
- Protocol numbers: the server's `protocol` and the app's sync protocol (`SYNC_DESIGN.md`) are independent; the entry says its app protocol inside its encrypted header.

## 12. Spec

FR-12.8 in `FUNCTIONNAL_SPECIFICATION.md` points to this document.

## 13. Implementation steps

1. **Storage and API (done 2026-12-25):** the store, the blob store, enrolment, the log, snapshots, blobs, events, the commands, tests, Docker.
2. **Hardening, as needed:** metrics, `LISTEN/NOTIFY` for wake-ups across processes, an S3 blob store.
3. **App side** (separate work, after the server is tried by hand with `curl`): the setting, the push and pull, the attachments, the status.
