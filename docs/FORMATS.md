# Cephal file formats

Cephal keeps your notes in open formats so that they stay readable for years, with or without Cephal (FR-11.7). This document describes every file Cephal writes: the Markdown export, the backup archive, `cephal.json` and the SQLite database.

Everything here is plain text, zip, JSON or SQLite 3. Nothing is encrypted or compressed in a format of Cephal's own, but the vault: its passwords and secrets are encrypted wherever they are, with standard methods (section 6).

## 1. The Markdown files

Cephal writes the same Markdown in three places:
- **Export as Markdown** of a note, a folder or everything (section 2);
- the `notes/` folder of a backup (section 3);
- **copy as Markdown** of the open note (Ctrl/Cmd+A twice, then Ctrl/Cmd+C), without the front matter.

### 1.1 One file per note

Each note is one UTF-8 `.md` file. Its name is the note title made safe for every system:
- `\ / : * ? " < > |` and control characters become `_`;
- runs of spaces become one space, and leading or trailing dots and spaces go;
- the name stops at 100 characters;
- Windows device names (`con`, `nul`, `com1`…) get a leading `_`.

When two items in one folder end up with the same name, the second gets the first 8 characters of its id: `Title-3f9c0a1b.md`.

A note with no title is `Untitled.md`, and a folder with no name is `Untitled folder`.

### 1.2 Front matter

The file starts with a YAML front matter between two `---` lines:

```yaml
---
id: 3f9c0a1b-5d2e-4b7a-9c1f-0e6d2a8b4c71
type: note
title: "My note"
created: 2026-03-02T09:14:00.000Z
updated: 2026-11-05T18:02:11.000Z
tags: ["project/cephal", "idea"]
aliases: ["Other name"]
---
```

| Key | Meaning |
|---|---|
| `id` | the note's id (a UUID), the same as in `cephal.json` and the database |
| `type` | `note` (or `webbookmark` for a bookmark at the folder level) |
| `title` | the title, as a JSON string, which is valid YAML |
| `created`, `updated` | dates in ISO 8601, UTC |
| `tags` | the tags used in the note, lowercase, without `#`; left out when there are none |
| `aliases` | the note's other names (FR-6.8); left out when there are none |

### 1.3 Body

Then comes the note, one block per paragraph:

| Block | Markdown |
|---|---|
| Title (first block) | `# Title` |
| Headings | `# `, `## `, `### ` |
| Paragraph | the text as typed |
| Bulleted list | `- item` |
| Numbered list | `1. item` (numbered again from 1 after anything else) |
| To-do | `- [ ] task`, `- [x] done` (the list block that holds them, FR-3.32, is not written) |
| Quote | `> text` |
| Code | a fenced block between three backticks |
| Table (FR-3.24) | a Markdown table (GitHub's): the header row, the separator line (`---`, `:---`, `:---:`, `---:` for the alignment), then the rows; `\|` for a pipe inside a cell; cells are not padded. A run of `|` lines with no separator line under the first stays text |
| Query (FR-8.6) | a fenced block opening with ```` ```query ````, holding the query as typed; its result is never written |
| Bookmark | `<https://example.com>` |
| Secret of the vault (FR-11.17) | `(secret in the Cephal vault)`: neither its name nor the secret |
| Image | `![file.jpg](attachments/<id>/file.jpg)` |
| PDF | `[file.pdf](attachments/<id>/file.pdf)` |
| Any other file (FR-9.12) | `[report.docx](attachments/<id>/report.docx)` |
| Recording of a voice note (FR-9.7) | `[voice-20261204-143200.wav](attachments/<id>/voice-20261204-143200.wav)` |

**Nested blocks (FR-3.28).** A block nested under another is written under it, indented by four spaces per level, as a Markdown list item, the only nesting Markdown has:
- a list item, numbered item or to-do keeps its marker; numbered items count among their siblings;
- any other nested block, and any block that has nested blocks, is written as a bullet: `- text`, `- ## heading`, `- > quote`;
- code and files under a block are indented without a marker, as list content.

```markdown
- Steps
    - book the hangar
        - detail
    - [ ] call
1. one
    1. one a
2. two
```

So a paragraph that holds nested blocks, or a nested paragraph, comes back as a bulleted item after an import. `cephal.json` keeps the exact tree.

Inside the text:
- `[[Title]]` is a link to the note with that title or alias, the same syntax as Obsidian, Logseq and Foam;
- `[[Title#Heading]]` is a link to a heading of that note (FR-5.15), as in Obsidian; the `#` has no space on either side, so `[[C#]]` or `[[Issue #12]]` are plain titles;
- `#tag` and `#topic/sub` are tags;
- `**bold**`, `*italic*`, `` `code` ``, `~~strikethrough~~`, `==highlight==` (the Obsidian syntax) and named links `[text](https://…)` are kept as typed;
- a due date of a to-do stays as typed, after the task.

A block that quotes another one with `((block-id))` is written as **the text of the quoted block**, so the file reads everywhere. A quoted block that was deleted is written as `deleted block`. The ids of quoted blocks are only kept in `cephal.json` and in the database.

Image, PDF and file links are relative paths to the `attachments/` folder of the export or the archive. With `../` they work from a note in a sub-folder.

### 1.4 Import

A folder of such files imports back into Cephal: drop it on the home screen, or use **Import Markdown files** in the backup menu. The title, tags and dates of the front matter are read back, and so are relative images, PDFs and files (a whole-line link to a local file other than `.md` or `.html`). `id` is not reused: an imported note is a new note. An indented list item (two or more spaces, or a tab, deeper than the item above) is nested under that item; `- ## text` and `- > text` give a heading and a quote. Pasting Markdown into a note does the same.

## 2. Export as Markdown

The export is available from the button on a note or folder tile, from the button in the editor bar, and from **Export everything as Markdown** in the backup menu.

| What | File |
|---|---|
| A note with no image, PDF or file | `Title.md` |
| A note with images, PDFs or files | `Title.zip`: `Title.md`, `attachments/…`, `README.txt` |
| A folder | `Folder.zip`: `Folder/` with its notes and sub-folders, `attachments/…`, `README.txt` |
| Everything | `Cephal.zip`: every top-level note and folder, `attachments/…`, `README.txt` |

An export holds no database and no `cephal.json`: to keep everything, including the trash and the version history, make a backup.

## 3. The backup archive

**Back up everything** writes one zip, `cephal-backup-YYYY-MM-DD.zip`. The automatic daily backup writes the same zip.

```
README.txt                 what each part is, for whoever opens the zip
manifest.json              what this archive is
pkm_database.db            the SQLite database (section 5)
cephal.json                the whole block tree (section 4)
notes/…                    every note as Markdown (section 1), in its folders
attachments/<id>/<name>    every image, PDF and file
```

`manifest.json`:

```json
{
  "format": "cephal-backup",
  "formatVersion": 2,
  "dbVersion": 12,
  "createdAt": "2026-11-25T08:00:00.000Z"
}
```

- `formatVersion` 1 archives (no `cephal.json`, no `notes/`) still restore.
- `dbVersion` is the schema version of the database. An archive from a newer Cephal is refused.

**Restore** reads `pkm_database.db`. If it is missing or damaged, it rebuilds the workspace from `cephal.json`. In that case the trash and the version history start empty, because only the database holds them. `notes/` is a readable copy and is never read back by a restore: changing a file there changes nothing.

## 4. `cephal.json`

The complete block tree, with nothing left out (FR-11.5). Cephal can rebuild a workspace from this file alone.

```json
{
  "format": "cephal-tree",
  "formatVersion": 1,
  "dbVersion": 12,
  "exportedAt": "2026-11-25T08:00:00.000Z",
  "blocks": [ <block>, ... ]
}
```

```json
block = {
  "id": "<uuid>",
  "type": "note | folder | paragraph | heading1 | heading2 | heading3 | listItem | numberedItem | todoItem | todoDone | todoList | table | tableColumn | tableRow | tableCell | quote | code | query | image | webbookmark | document | file | audio | vaultRef | vault | vaultItem | vaultRevision | vaultAccess",
  "order": 1.5,
  "createdAt": "<ISO 8601 UTC>",
  "updatedAt": "<ISO 8601 UTC>",
  "content": "<text>",
  "properties": {"key": "value"},
  "tags": ["topic/sub"],
  "links": ["<note id>"],
  "references": ["<block id>"],
  "children": [ <block>, ... ]
}
```

- `blocks` holds the top-level items, in order. A note's `children` are its blocks, and a block's `children` are the blocks nested under it (FR-3.28). `order` is the position among siblings; it is a number with decimals, so that an item can go between two others.
- `content` holds a different thing for each type:
  - the title of a note or folder;
  - the text of a text block;
  - nothing for a `table` (FR-3.24): its `children` are its columns, then its rows, each row's `children` its cells (`docs/TABLE_DESIGN.md`); the first row is the header;
  - the settings of a `tableColumn` as JSON, such as `{"align":"center"}`, or nothing when it has none;
  - nothing for a `tableRow`, the text of a `tableCell`; a cell's id is made from its row's and its column's (UUID v5 of `table-cell:<row id>:<column id>`), so a copy gives new ids to all three;
  - the URL of a bookmark;
  - the id of an item of the vault for a `vaultRef`, a secret shown in a note;
  - what section 6 says for `vault`, `vaultItem`, `vaultRevision` and `vaultAccess`, all encrypted or unreadable;
  - `attachments/<id>/<name>` for an image, a PDF or a file;
  - nothing for a `todoList`: the block that holds a run of to-dos (FR-3.32), its items as `children`.
- A note's `children` are its blocks, the first one being the title. A folder's `children` are its notes and folders.
- A `type` this version does not know comes from a newer version of Cephal (FR-12.9): it is restored as it is, with its content, and not searched or exported as Markdown until an update knows it.
- `properties`, `tags`, `links`, `references` and `children` are left out when empty.
  - `tags` are lowercase and have no `#`.
  - `links` are the notes reached with `[[Title]]`.
  - `references` are the blocks quoted with `((id))`.
- Property keys that Cephal itself uses:

| Key | Value |
|---|---|
| `system` | `inbox`, `journal` or `templates`: Cephal's own folders |
| `extracted_text` | the text read from an image (OCR) or a PDF; for a file, its name and, for `.txt` / `.md` / `.csv`, its text |
| `text_checked` | `1` on an image, PDF or file this device read and found no text in (not read again) |
| `pinned` | the place of a pinned item |
| `daily` | the day of a daily note |
| `aliases` | a JSON list of the note's other names |
| `collapsed` | `1` on a folded block |
| `todo_view` | on a `todoList`: `hide` (ticked to-dos hidden), `bottom` (moved to the bottom), or both, comma separated |
| `_name` | on an image, PDF, file or audio block: the name the user gave it, shown instead of its file's (the file keeps its name) |
| `_width` | on an image of a note: the share of the text's width it is drawn at, in percent, from 10 to 99 (FR-3.33); without it, the full width |

  A key starting with `_` is Cephal's too (the keys added since FR-12.9 start with it). Every other key is a property of the user's own.

## 5. The SQLite database

On desktop it lives in `data/` of the application support folder (Linux: `~/.local/share/cephal/data/`), next to `attachments/` and `backups/` (FR-11.12).

`pkm_database.db` is a SQLite 3 file, opened in WAL mode by Cephal. It is checkpointed before a backup, so the copy in the archive needs no `-wal` file. Its schema version is in `PRAGMA user_version`.

| Table | What it holds |
|---|---|
| `block` | `id`, `parent_id`, `type`, `order`, `created_at`, `updated_at` (milliseconds since 1970, UTC) |
| `block_content` | `block_id`, `content`: the text of each block |
| `block_content_fts` | the full-text index of `block_content` (FTS5), rebuilt from it |
| `block_property` | `block_id`, `key`, `value` (section 4) |
| `block_tags` | `block_id`, `tag`: the tags found in each block |
| `links` | the `[[links]]` from a block to a note |
| `block_references` | `source_block_id`, `target_block_id`: the `((references))` |
| `trash_item`, `trash_attachment` | the trash: each deleted item with its blocks as JSON in `payload`, kept 30 days |
| `note_version` | the version history of each note: the blocks as gzipped JSON in `payload`, kept 30 days |
| `block_embedding`, `note_embedding` | the semantic index, only while semantic search is on: one vector per text block and the mean per note, 384 signed bytes with a `scale` that turns them back into floats (bge-micro-v2, cosine similarity). Rebuilt from the text when missing |
| `sync_meta`, `sync_vv`, `block_clock`, `block_text`, `property_clock`, `sync_tombstone`, `sync_rename`, `sync_peer`, `attachment_meta`, `sync_dirty`, `sync_dirty_property` | sync (version 13; `block_clock.dead` and `block_clock.created_at` in version 14), empty while sync is off: the replica id and clock, the stamps of each block's position, type and content (a deleted block keeps its row, `dead = 1`), the text CRDT state of each text block (`docs/SYNC_DESIGN.md` §4.3), the stamps of properties, the deleted blocks, the size and SHA-256 of each attachment file sent or received (`attachment_meta`), and the writes not yet recorded. A file on its way from another device waits in `.sync_partial/` next to the database, never in a backup. Triggers on `block`, `block_content` and `block_property` fill `sync_dirty` and `sync_dirty_property` |

The text of the blocks is the source of truth: the sync tables describe it but do not replace it (`cephal.json` and the Markdown files leave them out). `block_tags`, `links`, `block_references`, the semantic index and the full-text index can all be rebuilt from it. The semantic model itself is not in the database or the backup: it is downloaded again when needed.

## 6. The vault

The passwords and secrets of the vault (FR-11.17, `docs/VAULT_DESIGN.md`) are ordinary blocks whose content is encrypted. They are the same in `cephal.json`, in the database and in the sync. Their names, sites and user names are encrypted too: what can be read without the key is that there is a vault, how many items and versions it has, and when they changed.

`client/tool/vault/open_vault.py` opens a vault from a backup, a `cephal.json` or a database, with the key of the recovery sheet and without Cephal. It is written from this section.

| Block | Parent | Content |
|---|---|---|
| `vault` | none | the header, as JSON |
| `vaultItem` | its `vault` | nothing; its id is the item's |
| `vaultRevision` | its `vaultItem` | one version of the item: the envelope below, in base64 |
| `vaultAccess` | its `vault` | JSON: a device that asks for the key, or the key sealed for that device. Erased once used |

### 6.1 The key

The vault key is 32 random bytes. It is in the header, encrypted by the recovery key:

```json
{"format": 1, "vault": "<vault id>", "key": "<key id, 16 hex digits>",
 "recovery": {"nonce": "<base64, 12 bytes>", "box": "<base64, 48 bytes>"}}
```

- **The recovery key** is 16 bytes, printed as 28 letters of [Crockford's base 32](https://www.crockford.com/base32.html) (`0123456789ABCDEFGHJKMNPQRSTVWXYZ`): 26 letters hold the 128 bits, followed by two zero bits; the last 2 hold the first 10 bits of their SHA-256. `O` is read as `0`, `I` and `L` as `1`; case, spaces and dashes do not matter.
- **`box`** is AES-256-GCM (ciphertext, then the 16-byte tag) of the vault key, with the key `HKDF-SHA256(recovery key, no salt, info "cephal vault wrap recovery v1")` and the associated data `cephal vault header v1|<vault id>|<key id>|recovery`.
- **The key id** is `HKDF-SHA256(vault key, no salt, info "cephal vault key id v1")`, 8 bytes.

A device keeps the vault key in the secure storage of its system. That copy is in no file of Cephal.

### 6.2 One version

```
1 byte, 0x01 | key id, 8 bytes | salt, 32 | nonce, 12 | AES-256-GCM ciphertext and tag
```

- The key is `HKDF-SHA256(vault key, salt, info "cephal vault revision v1")`.
- The associated data is four texts, each after its length on 4 bytes (big-endian): `cephal vault revision v1`, the vault's id, the item's id, the version's id.
- The plaintext is the length of the text on 4 bytes, the text in UTF-8, then zeros up to a multiple of 256 bytes.

The text is JSON:

```json
{"after": ["<version id>"], "at": 1798761600000, "device": "Phone",
 "data": {"kind": "login", "name": "Bank", "username": "me", "password": "…",
          "urls": ["https://bank.example"], "totp": "…", "note": "…"}}
```

- A version is never changed: saving adds one, whose `after` names those it follows. The item is the version that no other follows. When there are several, two devices changed it apart: Cephal merges them field by field, from the version they have in common.
- `deleted` is `true` for a deletion. The older versions are the history of the passwords.
- `kind` is `login`, `note` (a secure note, its text in `note`) or `vault`. `totp` is the secret of the one-time codes (RFC 6238), or its `otpauth://` address. A field with nothing in it is left out.
- `apps`, in a login, lists the Android apps it is for: `{"package": "com.bank", "cert": "<SHA-256 of the signing certificate, hexadecimal>", "name": "Bank"}`.
- A `vault` item joins another vault to this one: `vault` is its id, `key` its vault key in base64. The items of that vault stay under it, encrypted with its own key.
