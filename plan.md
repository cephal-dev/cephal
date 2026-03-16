# Cephal Development Plan

## Current Status: 🔄 STEP 9 Partially Complete

### Implementation Progress

| Step | Status | Description |
|------|--------|-------------|
| 0–7  | ✅ Done | Block editor foundation |
| 8    | ✅ Done | Block CRUD + persistence + home screen |
| 9    | 🔄 Partial | Parsing & indexing — links done, tags & block refs pending |
| 10   | ❌ Next | Backlinks & block references |
| 11+  | ❌ Planned | Advanced features |

---

## What's Working Now

### Editor
- **Block-based editing**: split (Enter), delete (Backspace at start of empty block), drag-and-drop reorder inside a note
- **Auto-formatting**: `# ` / `## ` / `### ` → headings; `- ` → list item; bare HTTP(S) URL → web bookmark
- **Heading hints**: placeholder text "Heading 1/2/3" shown in empty heading blocks
- **Web bookmarks**: `AnyLinkPreview` card in editor and home list; tapping opens URL in default browser
- **Note linking (`[[...]]`)**:
  - Typing `[[` opens an autocomplete overlay (note title + matching block content as subtitle)
  - Overlay searches all notes via FTS5, deduplicated per note, excludes current note
  - Selecting a note inserts `[[Note Title]]` inline
  - `[[Note Title]]` renders with primary color + underline
  - Tapping a `[[Note Title]]` span inside a block navigates to that note (saves current note first)
  - Links are persisted in the `links` table on every save
  - `LinkFormatter` stub exists (currently a no-op — to be completed)

### Persistence
- SQLite (sqflite + FFI for desktop), single `pkm_database.db`
- Tables: `block`, `block_content`, `block_property` (unused), `block_content_fts` (FTS5), `links`
- DB version 3; migrations are additive
- Notes + all child blocks saved transactionally on back navigation (`PopScope`)
- `parentId` preserved on save — notes inside folders stay inside folders
- Deleted blocks tracked within a session and removed on save

### Home Screen
- Note and folder creation; delete with cascade
- **Expandable folders** (`ExpansionTile`) showing nested notes and sub-folders recursively
- **Drag & drop**:
  - Drag a note or folder into another folder
  - Drag a folder to become a sub-folder
  - Drag a note or folder out of a folder back to root level
  - Cycle detection prevents dropping a folder into one of its own descendants
- **Full-text search** bar (FTS5, prefix matching) with weighted results:
  - Note title ×5, heading1 ×4, heading2 ×3, heading3 ×2.5, listItem ×1.5, paragraph ×1.0
  - Results show note title + matching block snippet; tapping opens the note

### Data Model
- `Block` + `BlockType` enum (note, folder, paragraph, heading1-3, listItem, quote, code, image, webbookmark)
- `BlockNode` — tree wrapper; `parentId` field preserved for folder nesting; `buildRootNodes()` assembles tree from flat DB list
- `BlockContent` — text content (separate table, FTS-indexed)
- `BlockProperty` — key-value metadata (model + DB exist, nothing writes/reads yet)
- `NoteLinkSuggestion` — autocomplete result model
- `SearchResult` — FTS search result model

### Services
- `BlockDatabase` — CRUD + `listHomeBlocks`, `getBlocksByNoteId`, `getBlockById`, `updateBlockParent`, `deleteBlockWithChildren`
- `BlockContentDatabase` — CRUD + FTS upsert/delete, `searchBlocks`, `searchNotesForLink`
- `LinkDatabase` — `syncLinksForBlock`, `getNoteIdByTitle`
- `IdFactory`, `BlockFactory`, `BlockContentFactory`

---

## Stubs / Not Yet Implemented

| Feature | Location | Notes |
|---------|----------|-------|
| Toolbar buttons (image, bullet, numbered list) | `editor.dart` | Empty `onPressed` handlers |
| `BlockProperty` read/write | `block_property_database.dart` | Model + DB exist, no callers |
| `LinkFormatter` | `formatters/link.dart` | Skeleton exists; atomic deletion of `[[...]]` on backspace not implemented |
| Tag parsing (`#tag`) | — | Not started |
| Block reference parsing (`((block-id))`) | — | Not started |

---

## What Needs Implementation Next

### STEP 9 (remainder) — Tags

The `[[links]]` part of Step 9 is done. What remains:

1. **`#tag` detection and autocomplete** in the editor (similar to `[[` overlay)
2. **`tags` and `note_tags` / `block_tags` tables** (DB version bump)
3. **`TagDatabase`** — `createOrGetTag`, `syncTagsForBlock`, `getTagsForNote`
4. **Tag rendering** in `buildTextSpan` (distinct color, e.g. amber/yellow)
5. **Tag filter on home screen** — filter note list by tag
6. *`((block-id))` references can be deferred to Step 10*

### STEP 10 — Backlinks & Block References

1. **Backlinks panel** at the bottom of the `Editor` page:
   - Query `links` table for all blocks that link to the current note
   - Show each source note title + the block content containing the link (context preview)
   - Tap to navigate to the source note
2. **Block reference syntax `((block-id))`**:
   - Parser in `BlockParser` utility class
   - `block_references` table
   - Transclusion render widget (show referenced block content inline, read-only)
3. **`BlockParser` utility** — centralise `[[...]]`, `#tag`, `((ref))` extraction (currently duplicated in `editor.dart` and `block_content_database.dart`)

### STEP 11 — Markdown Import / Export

1. **Export**: serialize `BlockNode` tree → Markdown (heading types, lists, links as `[[...]]`, fenced code blocks)
2. **Import**: parse Markdown file → create `BlockNode` tree and persist
3. Unlocks interoperability with Obsidian, plain-text workflows, long-term data ownership

### STEP 12 — Semantic Search (Advisory)

1. Generate per-block text embeddings (local model or on-device inference)
2. Store vectors in a `block_embeddings` table or separate file
3. "Related notes" panel — cosine similarity at note level
4. Semantic suggestions while typing (opt-in, never replaces explicit links)
5. Explain why results are suggested (spec requirement: no opaque AI)

### STEP 13 — Refactoring Tools

1. **Promote block → note**: extract a block (and its siblings) into a new standalone note, replace with a `[[link]]`
2. **Merge notes**: combine two notes' block lists into one
3. **Move block between notes**: drag-and-drop blocks across different notes
4. **Rename note**: update `[[Note Title]]` occurrences in all blocks that link to it

### STEP 14 — Performance Hardening

1. Virtualized list for home screen (>500 notes)
2. Lazy block loading in editor (load first N blocks, paginate)
3. Debounced persistence (save to DB on idle, not only on back navigation)
4. FTS index rebuild utility (run on startup if DB was externally modified)

### STEP 15 — Toolbar Completion

Currently stubs — implement:
1. **Bullet list button**: insert a `listItem` block at cursor
2. **Numbered list button**: insert a numbered `listItem` variant (requires new `BlockType.numberedListItem` or a `metadata` flag)
3. **Image button**: file picker → upload image → insert `image` block

---

## Architecture Notes

### Key Design Decisions Already Made
- **Block IDs are stable UUIDs** — never regenerated; backlinks, references, and transclusion all depend on this
- **`EditorBlock` is a view** — domain state lives in `BlockNode`; the editor is a projection
- **Persistence on back navigation** — not on every keystroke; acceptable for current scale
- **`order` is a `double`** — fractional ordering for drag-and-drop without rewriting all siblings
- **Links stored as raw `[[Title]]` text** in `block_content` plus a resolved `links` row — if title changes, the link row becomes stale (rename propagation is a STEP 13 concern)

### Spec Coverage Summary

| Spec Section | Status |
|---|---|
| 2. Data Model | ✅ Core done; `BlockProperty` unused |
| 3. Linking & Navigation | 🔄 `[[wiki links]]` done; backlinks, block refs, breadcrumbs pending |
| 4. Search & Discovery | 🔄 FTS keyword search done; tag filter, semantic search pending |
| 5. Tags & Metadata | ❌ Not started |
| 6. Writing & Capture | ✅ Friction-free writing, keyboard-first |
| 7. Editing & Refactoring | 🔄 Block reorder + drag done; promote/merge/move pending |
| 8. Graph Views | ❌ Not started |
| 9. Media & Content | 🔄 Web bookmarks done; images stub; code/math not started |
| 11. Performance & Scale | 🔄 Functional; not hardened for 50k+ notes yet |
| 12. Storage & Ownership | ✅ Local SQLite; export not yet implemented |
