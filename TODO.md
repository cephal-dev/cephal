# Cephal — TODO

Implementation status against `FUNCTIONNAL_SPECIFICATION.md`. Each item cites the requirement it implements (FR-x.y). Status was checked against the code on `main` (ae919bb, after PR #59) plus branch `feat/backup-restore` (FR-11.4).

Legend: `[x]` done · `[~]` partial (details inline) · `[ ]` not started

Everything is in scope for v1 unless marked **Later**.

---

## 0. Suggested order

1. ~~Foundations: unique note titles, `BlockParser`, attachment copy, debounced autosave~~ (done, branch `feat/foundations`)
2. ~~Backlinks panel and rename propagation~~ (done, branch `feat/backlinks-rename`)
3. ~~Tags~~ (done except FR-6.7, branch `feat/tags`)
4. ~~Process shared content, wire OCR and PDF text extraction~~ (done except iOS share extension, branch `feat/capture`)
5. ~~Home-list tag filter (finishes FR-6.5)~~ (done)
6. Markdown / JSON export, import, backup (hybrid backup archive done: database + `cephal.json` + Markdown files with front matter; Markdown import done, FR-11.3; next: an import action for mobile, and exporting one note or folder on its own; backup and restore done, FR-11.4; one note can be copied to the clipboard as Markdown, FR-11.2; files export, import and JSON still to do)
7. ~~Block references and transclusion~~ (done except a reference inside a sentence being transcluded, FR-5.11, and scrolling to the block, FR-5.13)
8. ~~Refactoring tools~~ (done, FR-10.1 to FR-10.4 and FR-10.6; drag a block onto another note and a 'move to' for several blocks still to do)
9. Semantic search
10. Graph views
11. CRDT design, then P2P sync
12. ~~i18n~~ (done, FR-14.1); accessibility (FR-14.3), performance hardening

---

## 1. Data model (spec 2)

- [x] FR-2.1/2.2 Block model: stable UUID, type, parent, fractional `order`, timestamps, separate content table
- [x] FR-2.3 Single parent per block
- [x] FR-2.4 Cycle detection when moving folders
- [x] FR-2.5 Cascade delete (confirmation not verified)
- [x] FR-2.8 Creation / modification dates stored
- [x] FR-11.6 Additive DB migrations (currently version 8; migrations are not reversible, so back up before testing on real data)
- [x] FR-2.6 Unique note titles (case-insensitive, trimmed): checked on save with an edit / "Title (2)" dialog; DB v5 migration renames existing duplicates. Rename UI and link rewriting are FR-5.5
- [ ] FR-2.8 UI to show creation / modification dates
- [~] FR-2.9 Custom properties: data layer is now live (`block_property` table created by DB v7, `BlockPropertyDatabase.setValue/getValue/findBlockWith`) and used internally (Inbox marker, extracted text); **no user-facing property panel yet**, not searchable
- [ ] FR-2.10 Source reference on media and notes (original URL / file name, import date)
- [x] FR-2.11 Attachments copied into app storage (`AttachmentStore`), blocks store a relative `attachments/<id>/<name>` reference; legacy absolute paths are migrated at startup
- [x] FR-2.12 Attachment deleted when its last block is deleted, from the home screen or from inside a note (the cross on an image / PDF, or an unsaved one added and removed)
- [x] Block types without UI: `quote` and `code` now have an editor UI; `numberedItem` was added to the enum (additive, no migration)
- [~] `BlockRepository`: parent/child queries are still a TODO (`block_repository.dart:71`)
- [ ] Remove or implement empty files: `models/workspace.dart`, `models/node.dart`, `components/draggable_block_tile.dart`

## 2. Editing (spec 3)

- [x] FR-3.1 Enter splits a block
- [x] FR-3.2 Backspace on empty block deletes it (protected blocks respected)
- [x] FR-3.3 Reorder blocks by drag-and-drop inside a note
- [x] FR-3.7 `# ` `## ` `### ` headings
- [x] FR-3.8 `- ` list item
- [x] FR-3.12 Bare URL becomes a web bookmark
- [x] FR-3.17 Atomic note save
- [x] Image, PDF (document) and bookmark blocks render
- [~] FR-3.5 Switch block type: the slash menu converts a block to any text type (paragraph, headings, bullets, numbered, quote, code); no drag-free way yet to convert an image / bookmark
- [x] FR-3.18 Save on back navigation and 2 s after the last keystroke (serialised save queue); a duplicate title is not autosaved
- [ ] FR-3.4 Drag blocks between notes
- [ ] FR-3.6 Undo / redo across blocks
- [x] FR-3.9 Numbered list: `1. ` (any number) makes a `numberedItem`; Enter carries the list on, Enter on an empty item ends it; the number is the position in the run of numbered items
- [x] FR-3.10 Quote: `> ` makes a quote (left bar, italic); Enter goes back to a paragraph
- [~] FR-3.11 Code block: ` ``` ` makes a monospace block on a tinted background; Enter adds a line, Enter on an empty last line leaves it; no heading / bullet / link / tag / reference / URL shortcut applies inside and its text is not indexed for tags, links or references. **No syntax highlighting yet**
- [ ] FR-3.13 Inline styles: bold, italic, inline code
- [ ] FR-3.14 Math (LaTeX), inline and block
- [x] FR-3.15 Image / PDF inserted from the slash menu (file picker, copied into the app, text indexed in the background after the note is saved); a cross on the block removes it
- [x] FR-3.16 Slash menu: `/` at the start of a word (not in the title or in code) lists block types and the image / PDF actions, filtered as you type; arrows, Enter / Tab and Escape drive it, a tap works too
- [~] FR-3.19 Desktop keyboard shortcuts: Ctrl/Cmd+N (quick note) and Ctrl/Cmd+A then Ctrl/Cmd+C (select every block, copy the note as Markdown) done; search, move block and indent still missing
- [x] A new note nobody typed in is not saved (abandoned quick notes no longer clutter the Inbox); an existing note that is emptied is still saved
- [ ] Decide whether a formatting toolbar returns: the editor `AppBar` is now empty and the old toolbar is gone

## 3. Organisation and navigation (spec 4)

- [x] FR-4.1 Home lists root folders and notes
- [x] FR-4.2 Expandable nested folders
- [x] FR-4.3 Drag into folder, onto breadcrumb, back to root
- [x] FR-4.4 Breadcrumbs as navigation and drop targets
- [x] FR-4.5 FAB: new note, quick note (Inbox), image, PDF; it folds back after any action
- [x] FR-4.6 Light / dark theme
- [ ] FR-4.7 Sort options (manual, title, created, modified)
- [x] FR-4.8 Quick capture: "Quick note" action in the + button, app-icon shortcut "New note" (Android and iOS, `quick_actions`) and Ctrl/Cmd+N on the home screen all open an empty note in the Inbox, whatever folder is showing. Ctrl/Cmd+N listens to the hardware keyboard, so it works wherever the focus is, including inside a note and after coming back from one. The app-icon shortcut is **not tested on a device**
- [ ] FR-4.9 Virtualised home list for thousands of items

## 4. Linking (spec 5)

- [x] FR-5.1 `[[` autocomplete overlay
- [x] FR-5.2 Insert and render `[[Title]]`
- [x] FR-5.3 Tap a link to navigate (saves first)
- [x] FR-5.4 Links indexed on save (`links` table, `LinkDatabase`)
- [x] FR-5.5 Renaming a note (editing its title) rewrites `[[Old]]` to `[[New]]` in all linking blocks, in the same transaction as the save; open editors update their in-memory blocks through `NoteRenameEvents`. Case changes count as a rename
- [x] FR-5.6 Backspace right after a `[[link]]` or `((reference))` deletes all of it, and Delete right before it too (`AtomDeleteFormatter`, works on hardware and soft keyboards)
- [x] FR-5.7 A link to a title with no note is drawn dashed in the error colour; activating it offers to create the note (in the folder of the current note, the Inbox at the root) and opens it. Checked 0.5 s after typing stops, on opening, and after a rename
- [x] FR-5.8 Backlinks panel at the bottom of a note (grouped by source note, block text as context, tap to navigate; hidden when empty)
- [x] FR-5.9 "Unlinked mentions" section under the backlinks: whole-word, case-insensitive mentions in other notes (never a note's title block); "Link" rewrites them to `[[Title]]` (text, full-text index, links table) and open editors follow (`BlockTextEvents`)
- [x] FR-5.10 `((` opens a block search (text blocks only: never a note title, a reference or the block itself) and inserts `((block-id))`
- [~] FR-5.11 A block that is only `((id))` is drawn as a card with the original's text and its note name. **A reference inside a sentence is not transcluded**: it stays as raw `((id))` text in italics (replacing text in a text field would break cursor offsets)
- [x] FR-5.12 Editing the card edits the original: in memory when it is in the same note, in the database otherwise (text, full-text index, tags, links, references), and open editors follow (`BlockTextEvents`)
- [~] FR-5.13 A referenced block shows a link badge with the count (refreshed on opening, after each save and after coming back from another note); tapping it lists the referencing blocks and opens their note. **Opening goes to the note, not scrolled to the block**
- [x] FR-5.14 Deleting a referenced block in a note (empty block or merge) or a note / folder from the home screen asks first and says how many references will break; references to a deleted block read "Deleted block"
- [x] `block_references` table (DB v8, no foreign key on the target so a reference survives its target; backfilled at migration; rebuilt on each save)
- [x] `BlockParser` (`lib/utils/block_parser.dart`) centralises `[[...]]`, `#tag`, `((ref))` parsing and link renaming; the editor and text controller use it

## 5. Tags and properties (spec 6)

- [x] FR-6.1 `#` autocomplete (existing tags, most used first) and distinct colour; a lone `#` at the start of a block stays a heading marker
- [x] FR-6.2 Tags stored on the block (`block_tags`, DB v6, rebuilt on every save and backfilled at migration), aggregated onto the note in queries
- [x] FR-6.3 Nested tags (`#topic/subtopic`); a parent tag counts and lists its children
- [x] FR-6.4 Tags page (tree with counts) and a page per tag listing blocks grouped by note
- [x] FR-6.5 Filter by tag from the search bar: typing `#` suggests tags, a picked (or finished `#tag `) tag becomes a removable chip in the bar; several tags = AND, nested tags included. With text, the search is limited to the notes carrying all the tags; without text the home list shows those notes from every folder. Also available from the Tags page
- [ ] FR-6.5 follow-up: Backspace on an empty search field removes the last tag chip (today only the chip's cross does); to be done if wanted
- [x] FR-6.6 Rename / delete a tag everywhere (text, full-text index, tag index; nested tags follow; delete keeps the words as plain text)
- [ ] FR-6.7 Note type as a property; templates

## 6. Search (spec 7)

- [x] FR-7.1 Full-text search, prefix matching (FTS5)
- [x] FR-7.2 Block-type weighted bm25 ranking
- [x] FR-7.3 Results with title and snippet
- [ ] FR-7.4 Fuzzy matching
- [ ] FR-7.5 Filters: tag, date, type, source
- [x] FR-7.6 Search covers text extracted from PDFs and images (full-text index of the media block; the file reference itself is not searchable). A result shows only the file name (with a PDF or image icon), never the extracted text; files are not offered as `[[link]]` targets. Tapping a PDF result opens it, an image result opens its folder
- [ ] FR-7.7 Index rebuild action
- [ ] FR-7.8 Local embeddings per block (prototype in `ia/`: `embed.py`, `run_onnx.py`, MiniLM and bge-micro ONNX; `ner.py` is empty)
- [ ] FR-7.9 Semantic results merged with keyword results, labelled as semantic
- [ ] FR-7.10 "Related notes" panel
- [ ] FR-7.11 Semantic suggestions while linking or searching (never auto-inserted)
- [ ] FR-7.12 Explanation for every suggestion
- [ ] FR-7.13 Settings switch that disables all semantic features and stops embedding
- [ ] FR-7.14 Incremental background embedding that never blocks the UI
- [ ] Decide model (MiniLM vs bge-micro), and whether models ship in the app or download on first use (about 160 MB of ONNX files currently in git; consider Git LFS)

## 7. Views (spec 8)

- [ ] FR-8.1 Local graph (current note and neighbours)
- [ ] FR-8.2 Global graph with filters (tag, link type, time range)
- [ ] FR-8.3 Graph as navigation (centre, open, show neighbours)
- [ ] FR-8.4 Linked-notes, tag-based and search-driven list views
- [ ] Choose a graph rendering library; plan sampling or clustering for large graphs

## 8. Media and capture (spec 9)

- [x] FR-9.1 Pick image and PDF with the file picker
- [x] FR-9.5 In-app PDF viewer
- [~] FR-9.2 Share target: `CaptureService.handleShared` saves a shared URL as a bookmark, other text as a note (first line = title), images and PDFs as media blocks, all in the Inbox, with a confirmation message; content shared while the app was closed is no longer lost. Android filters cover text, images, PDFs and multiple files. **iOS still needs a Share Extension target in Xcode** (native work, not done); not yet tested on a device
- [~] FR-9.3 OCR runs in the background on every image added (picker or share) and the text is indexed (`MediaIndexer`); failure (e.g. Tesseract not installed on desktop) just leaves the image unindexed. **Not tested on a device**: only the surrounding pipeline is covered by tests
- [x] FR-9.4 PDF text extraction (Syncfusion, in a background isolate) and indexing, covered by a test on a generated PDF. Scanned PDFs without a text layer are not OCRed
- [ ] FR-9.6 PDF annotation (**Later**)
- [ ] FR-9.7 Audio notes and transcription (**Later**)

## 9. Refactoring (spec 10)

The tree button in the editor's bar (`_refactorMenu` in `editor.dart`) acts on the block the caret was last in; right click (desktop) or long press (phone) on a text block adds the same entries (Turn block into a note, Move block to, Split note here) after Cut / Copy / Paste (`contextMenuBuilder` in `blocks/text.dart`). Image, PDF, bookmark and reference blocks have no such menu yet. `RefactoringService` does the work in one SQLite transaction each and returns an `undo`; blocks keep their id, so references, tags and the links written in them follow. `RefactoringEvents` tells the open editors (including the ones lower in the navigation stack) to reload, or to close when their note is gone, so a stale editor never saves over a refactoring.

- [x] FR-10.1 Promote block to note: asks for a title (suggested from the block's text), creates the note in the same folder, moves the block in under a new title block and leaves a paragraph `[[Title]]` where it was
- [x] FR-10.2 Split note at the cursor: the blocks from the one the caret is in to the end move to a new note; a `[[link]]` to it is left in their place. The first block (the title) cannot be a split point
- [x] FR-10.3 Merge notes: "Merge a note into this one" picks a note by search, asks to confirm, appends its blocks, rewrites `[[Source]]` to `[[Target]]` in every block (text, full-text index, `links` table) and deletes the source note. Merging the open note into another one is not offered
- [x] FR-10.4 Move block between notes with "Move block to…" (note picker with search), from the tree button or from the block's context menu. Moves one block at a time; **no drag-and-drop between notes** (FR-3.4) and no multi-block selection yet
- [x] FR-10.5 Rename note (see FR-5.5)
- [x] FR-10.6 Undo: a message with an Undo button for 10 s after each operation. It is meant to be used right away: text typed in a note created by the operation goes with that note when undone, and a rewritten link is restored only in the blocks the merge changed. Undo is not kept across restarts and there is no redo
- [ ] Blocks that are inside a block (nesting) are not a thing yet, so every refactoring works on a flat list of blocks
- [ ] The refactoring menu is a desktop-style popup in the app bar; check it on a phone

## 10. Storage, export, ownership (spec 11)

- [x] FR-11.1 Local SQLite as source of truth
- [~] FR-11.2 Markdown export: the whole workspace is written as Markdown files in the `notes/` folder of the backup archive (`MarkdownFiles`): folders become directories, one `.md` per note with a YAML front matter (`id`, `type`, `title`, `created`, `updated`, `tags`), `[[links]]` and `#tags` as typed, block references replaced by the text they point to, images and PDFs as relative links to `attachments/`, file names made safe and unique (`Title-<id>.md` on a clash). One note can also be copied to the clipboard (Ctrl/Cmd+A twice, then Ctrl/Cmd+C). Still to do: export one note or one folder to a file on its own; no escaping of Markdown characters in the text; empty folders are not written (they are in `cephal.json`)
- [x] FR-11.3 Markdown import, two paths (`MarkdownParser`, `MarkdownImporter`):
  - **Paste** (Ctrl/Cmd+V, mobile paste menu) into a note is parsed into blocks (`PasteFormatter` spots it in the input formatters, `RichTextEditorState._pasteMarkdown` inserts); a word, a sentence or a URL still pastes as text.
  - **Drag and drop on desktop** (`desktop_drop`): `.md` files and folders of them create notes and folders in the folder dropped on (folder tile, breadcrumb item) or in the folder being shown (`ImportDropRegion` registry, one `DropTarget` on the home screen).
  - Reads headings, lists, numbered items, quotes, fenced code, bookmarks, images and PDFs (relative files are copied), YAML front matter (`title`, `tags`, `created`, `updated`); a title already used gets `(2)`; links resolved after the whole batch. Tests cover the parser, the importer (incl. the `notes/` folder of a backup coming back as the same notes), the paste in a real editor and the drop regions. **The drop itself is not tested with a real file manager** (the OS drag cannot be simulated): only what happens once the paths are known
  - Not done: one line is one block (a hard-wrapped paragraph becomes several blocks); nesting is flattened; inline styles, tables, callouts and Obsidian `![[embeds]]` / `[[a|alias]]` are kept as text; no import action on mobile (no drag and drop there) and Markdown files shared to the app are skipped; dropping on an open note does nothing; no undo of a paste or an import
- [x] FR-11.4 Full backup and restore: the backup button in the home bar writes one hybrid zip (`README.txt`, `manifest.json` v2, the checkpointed `pkm_database.db`, `cephal.json`, `notes/*.md`, `attachments/`); a v1 archive still restores; if the database in the archive is missing or damaged the workspace is rebuilt from `cephal.json` (the user is told); restore checks the archive aside (manifest, schema version not newer, `integrity_check`, no path leaving the folder), asks for confirmation, swaps the files and reopens (older schemas migrate), and puts the previous data back if that fails (`BackupService`, `BackupActions`). **Not tested on a device** (mobile save goes through `FilePicker.saveFile` with bytes, held in memory)
- [x] FR-11.5 JSON export of the full block tree: `cephal.json` in the backup archive (`CephalTree`: nested blocks with id, type, order, dates, text, properties, tags, links, references); a test deletes a whole workspace and rebuilds it from the JSON identically. No separate "export JSON" action
- [~] FR-11.7 Document the export formats: the archive's own `README.txt` describes every part and the `cephal.json` format; still to do: a standalone document in the repo

## 11. Synchronisation (spec 12)

- [ ] **Design first:** CRDT data model (per-block text history, deletion tombstones, stable cross-device ordering); decide whether moves and reparenting are in scope (spec section 19)
- [ ] FR-12.1 Local-network P2P sync, no server (unmerged work on branch `local-p2p-sync`, 2 commits)
- [ ] FR-12.2 Explicit pairing (code or QR) and encrypted transport
- [ ] FR-12.3 Incremental sync that never blocks local use
- [ ] FR-12.4 Attachment sync
- [ ] FR-12.5 CRDT conflict resolution
- [ ] FR-12.6 Reconcile deletes with concurrent edits
- [ ] FR-12.7 Sync status per device and error display
- [ ] FR-12.8 Self-hosted sync server on the Go backend (**Later**; `server/` has one `notes.go` handler and is not integrated)

## 12. Internationalisation and accessibility (spec 14)

- [x] FR-14.1 French and English UI: ARB files in `client/lib/l10n/` (`app_en.arb` is the template, `app_fr.arb`), generated `AppLocalizations`, system language with a manual override (language button in the home bar, saved with `shared_preferences`). Every new user-facing string goes in both ARB files (`test/l10n_test.dart` checks they match). Left in English on purpose: text stored as data (the `Inbox` folder, `Untitled` titles given to captured notes), the Markdown export and debug messages
- [ ] FR-14.3 Font scaling, WCAG AA contrast in both themes, accessible labels

## 13. Performance (spec 15)

- [ ] FR-15.1 Profile typing and navigation in large notes
- [ ] FR-15.2 Measure search latency at 50 000 notes (target under 100 ms)
- [ ] FR-15.3 Benchmark with 50 000+ notes (startup, home, search)
- [ ] FR-15.4 Lazy block loading in long notes
- [ ] FR-15.5 Throttle background work (embedding, OCR, extraction, sync)
- [ ] FR-15.6 Startup to a usable home screen in under 2 seconds on a mid-range phone

## 14. Extensibility (spec 16, Later)

- [ ] FR-16.1 Custom commands and scripting
- [ ] FR-16.2 User-defined views
- [ ] FR-16.3 Public local API

## 15. Quality and housekeeping

- [x] Tests: 309 tests in `client/test/` (models and formatters, editor blocks and slash menu, translations, example notes, `BlockParser`, note titles, attachments, links and backlinks, tags, capture and media indexing, FAB folding, Ctrl+N, one-at-a-time guard, backup and restore, Markdown import, refactoring); the data layer is tested against an in-memory SQLite
- [x] CI: `.github/workflows/ci.yml` runs `flutter analyze` and `flutter test`
- [x] `README.md` and `client/README.md` written
- [x] `CLAUDE.md` updated to match the current code
- [x] `plan.md`, `client/CODE_IMPROVEMENTS_SUMMARY.md` and the empty `client/TODO.md` removed (merged here and into the spec)
- [x] Unused dependencies `english_words` and `image_picker` removed
- [x] Backup and restore (and the readable `notes/` folder of the archive), pasting Markdown and dropping Markdown files are in the "Getting started" example notes (`sample_content.dart`, English and French)
- [ ] More tests: the backup menu (widget test), `BlockRepository`, search ranking, the editor and home screens (widget tests need the database singleton, see `BlockDatabase.useDatabaseForTesting`), navigation
- [x] First launch creates a "Getting started" folder with two example notes that explain and use every feature (`SampleContent`, only on a brand-new database, never again once deleted; written in the system language, English or French, FR-14.1). Keep it in sync when a feature lands
- [ ] Clean up the branches `41-extract-text-from-pdf-automatically`, `ai-dev`, `local-p2p-sync`, `feat/editor-blocks` and `feat/hybrid-archive` once their work is merged or abandoned (checked: not merged by git, but `feat/hybrid-archive` was part of the backup PR and `feat/editor-blocks` is probably in `main`: verify before deleting)
- [x] Merged branches deleted (local and `origin`)
