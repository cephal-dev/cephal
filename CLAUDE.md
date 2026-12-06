# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Cephal** is a local-first, block-based personal knowledge management (PKM) app (similar to Notion/Obsidian) for a single personal user. The Flutter client stores all data locally in SQLite. A Go backend skeleton exists in `server/` but is not integrated.

Product requirements live in `FUNCTIONNAL_SPECIFICATION.md` (numbered FR-x.y). Implementation status and remaining work live in `TODO.md`. Keep both up to date when a feature lands.

## Commands

### Flutter Client (primary development target)

```bash
cd client

flutter pub get                 # install dependencies
flutter run -d linux            # run (or android, ios, windows, macos)
flutter build linux             # build (or windows, macos, apk, ios)
flutter analyze                 # lint
flutter test                    # unit tests
dart run flutter_launcher_icons # regenerate icons (flutter_launcher_icons.yaml)
dart run flutter_native_splash:create  # regenerate splash (flutter_native_splash.yaml)
dart run tool/fetch_dictionaries.dart  # Hunspell dictionaries for spell check on Linux (assets/dictionaries/, not in git)
linux/packaging/build_deb.sh 1.2.0   # after flutter build linux --release: build/deb/cephal_1.2.0_amd64.deb (FR-11.13)
windows\packaging\build_installer.ps1 1.2.0   # on Windows, after flutter build windows --release: Inno Setup installer + portable zip in build\windows\installer (FR-11.13)
```

### Go Server (skeleton, not integrated)

```bash
cd server
go run main.go
go build
```

### Tests

`client/test/widget_test.dart` holds unit tests for `BlockNode`, `BlockContent`, `HFormatter` and `ListFormatter`. Database layers, repositories and widgets are not yet covered. CI (`.github/workflows/ci.yml`) runs `flutter analyze` and `flutter test` on pushes and pull requests, and on `windows-latest` builds the Windows app (`flutter build windows --release`, executable `cephal.exe`) and runs `flutter test` there too (Flutter cannot cross-compile to Windows: Windows problems are found by pushing and reading the run). A `v*` tag runs `.github/workflows/release.yml`: on Windows, the release build packed by `client/windows/packaging/build_installer.ps1` (Inno Setup script `cephal.iss`: per-user install, Start menu, uninstaller; never change its `AppId`) as `cephal-X.Y.Z-windows-x64-setup.exe` and a portable zip, signed only once the Azure Trusted Signing secrets exist; the same Windows job runs as a dry run (packages kept as a run artifact, nothing released) by hand or on a pull request touching `client/windows/` or the workflow. On Linux: tests, Linux release build, `.deb` attached to the GitHub release (Ubuntu 24.04; `Depends` from `dpkg-shlibdeps`, so a new linked system library needs nothing, but a library opened at run time (FFI, like `libhunspell`) or a program run by the app (like `parecord`) goes in `Recommends` of `build_deb.sh`). `.github/workflows/ios.yml` builds iOS on `macos-26` (Xcode 26 SDK, needed by `workmanager_apple` and by the App Store): unsigned on pull requests touching `client/ios/`, signed with an App Store Connect API key (automatic signing, `client/ios/ExportOptions.plist`) and uploaded to TestFlight on a `v*` tag or a manual run; secrets listed at the top of the workflow. iOS needs 15.6 at least (`whisper_ggml`), set in the Xcode project and `client/ios/Podfile`, which also declares `share_handler_ios_models` from the plugin's folder. SQLite takes a limited number of parameters per statement: an `IN (...)` over ids that can grow with the workspace must be cut in chunks (`BlockContentDatabase.maxParameters`) or go through a temporary table.

## Architecture

### Core Concept: Block-First

Everything is a `Block`. Notes, folders, headings, paragraphs, images, documents and bookmarks are all blocks distinguished by their `BlockType`. Blocks form a tree via `parentId` — a note's children are its paragraph/heading/list blocks; a folder's children are notes and folders.

### Data Flow

```
SQLite (pkm_database.db)
  ↓
Database singletons (BlockDatabase, BlockContentDatabase, LinkDatabase)
  ↓
BlockRepository
  ↓
Domain models (Block, BlockContent, BlockNode)
  ↓
HomeStateManager / NavigationService  →  HomePage
  ↓
Editor (RichTextEditor → EditorBlock widgets)
  ↓
User types → CustomTextController updates BlockNode.blockContent
  ↓
On back navigation → _persistNote() → transactional upsert to SQLite
```

### Key Layers

- **`client/lib/models/`** — Domain models
  - `Block` + `BlockType` enum (note, folder, paragraph, heading1-3, listItem, numberedItem, quote, code, todoItem, todoDone, image, webbookmark, document, file, audio, query); `attachmentTypes` / `attachmentTypesSql` / `BlockType.isAttachment` list the types whose content is an attachment reference (image, document, file, audio): use them, never a list of your own; likewise `verbatimTypes` / `verbatimTypesSql` / `BlockType.isVerbatim` (code, query) for the types whose text is kept as typed: no tag, link or reference is read in it, no Markdown shortcut applies
  - `BlockNode` — tree wrapper; `BlockNode.buildRootNodes()` converts flat DB list → tree; factories `NoteFromScratch`, `paragraphFromScratch`, `heading1FromScratch`
  - `BlockContent` — text content of a block (separate table for FTS support)
  - `BlockProperty` — key-value metadata; app keys in `BlockPropertyDatabase` (`system`, `extracted_text`, `pinned`, `daily`, `aliases`, see `internalKeys`), the user's own shown in the property panel
  - `HomeSort` (`home_sort.dart`) — order of the home list (FR-4.7), applied by `HomeStateManager` after each load
  - `NoteLinkSuggestion`, `SearchResult` — result models for link autocomplete and search
  - `tree_node.dart` — generic tree node with child unloading; `node.dart` and `workspace.dart` are empty placeholders

- **`client/lib/services/`** — Data and app services
  - **Nested blocks (FR-3.28, `docs/NESTING_DESIGN.md`)**: a content block's `parent_id` is its note at the top level and **the block above it when nested**. Never read `parent_id` as "the note": use `database/note_tree_sql.dart` (`NoteTreeSql.noteBlocks` down from a note, `blockNote(start)` up from a query's own matches, `blocksOfNotes` for whole-note passes, `isTitle`, depth guard 64), `BlockDatabase.noteIdOf`, `BlockDatabase.getBlocksByNoteId` (the whole subtree in document order) and `models/note_tree.dart` (`NoteTree.of`, `NoteTree.documentOrder`). `order` is among siblings; the title is the note's first direct child
  - `data_folder.dart` — the fixed data folder of the desktop app (FR-11.12): `<application support>/data` (on Linux `~/.local/share/cephal/data`, named after the app and not its application id `fr.cephal.cephal`; the data and `carryOverLinuxSettings` the settings of the old id `io.tilmant.cephal` are copied, the secure storage, keyed by the id, is not), old `.dart_tool` databases copied there, never overwritten, the user asked when there are several; `data_folder_startup.dart` (`useFixedDataFolder`, in `main` before anything uses `getDatabasesPath`), screens in `components/data_folder_screens.dart`
  - `database/` — `BlockDatabase` (owns the DB, version 14, WAL mode), `BlockContentDatabase` (content + FTS5 + weighted search), `LinkDatabase` (`links`, backlinks, link rewriting), `TagDatabase` (`block_tags`, usage, rename/delete), `NoteTitles` (unique titles), `BlockPropertyDatabase`, `BlockReferenceDatabase` (`block_references`, `((id))` references, transclusion lookups, mentions' sibling of links) — singletons via `instance`
  - `factories/` — `BlockFactory`, `BlockContentFactory`, `BlockPropertyFactory`, `IdFactory` (`named` / `system`: UUID v5, the same id on every device for the Inbox, Journal and Templates folders, the note of a day and the sample content, sync design §5.6; `BlockDatabase.freeId` falls back to a random id when the trash holds the fixed one)
  - `home_state_manager.dart` — home screen state (current folder and chain, drag state, delete, move); it holds **one folder level** (`BlockDatabase.listChildHomeBlocks`), so code that needs a note outside the folder shown uses `nodeById` (reads the database), never `findNodeById` alone
  - `navigation_service.dart` — note/folder/PDF navigation
  - `media_picker_service.dart` — image, PDF and any-file picking
  - Files (FR-9.12): `BlockType.file`, `utils/file_kinds.dart` (block type and kind from a name, 100 MB threshold), `components/file_attachment.dart` (icon, size, open with the system app through `open_filex` on mobile, save a copy, confirm a big file), `editor/blocks/file.dart` (`FileCard`), `editor/widgets/file_drop_area.dart` (files dropped on a note on desktop, `RichTextEditorState.insertFiles`)
  - `share_handler_service.dart` — receives content shared by other apps (including content received while the app was closed)
  - `sample_content.dart` — the "Getting started" folder and two example notes created on the first launch (new database only); update its text when a user-facing feature changes
  - `capture_service.dart` — Inbox folder, notes/bookmarks/media created from shared or captured content
  - `backup_service.dart` — full backup / restore as one hybrid zip (FR-11.4: `README.txt`, `manifest.json`, `pkm_database.db`, `cephal.json`, `notes/*.md` with YAML front matter, `attachments/`); restore validates aside, falls back to `cephal.json` when the database is unusable, swaps files, rolls back on failure; the readable layers are built in `services/export/` (`workspace_snapshot.dart` reads the tree, `cephal_tree.dart` is the JSON, `markdown_files.dart` the notes, `archive_readme.dart` the README); UI in `components/backup_actions.dart` (home bar menu)
  - `export/item_export.dart` — export as Markdown of one note (`.md`, or `.zip` with its attachments), one folder or everything (`.zip`, FR-11.2), from the same `MarkdownFiles` as the backup; UI and the "Import Markdown files" picker in `components/export_actions.dart` (backup menu, tile button, editor bar). File formats are documented in `docs/FORMATS.md` (FR-11.7): update it when a format changes
  - `markdown_importer.dart` — Markdown files and folders to notes and folders (FR-11.3); the Markdown is read by `utils/markdown_parser.dart` (one line = one block, YAML front matter, title rules); the home screen's single `DropTarget` finds the folder dropped on through the `ImportDropRegion` registry (`components/import_drop_region.dart`)
  - `note_versions.dart` — version history (FR-2.14): `snapshotIfDue` (called in the editor's save transaction, before the overwrite), `list`, `blocksOf`, `diff`, `restore` (takes a `before-restore` version first); UI in `components/version_history_page.dart` (history list and comparison / restore page), opened by the clock button of the editor
  - `trash_service.dart` — move to the trash / restore / purge (FR-2.13); `home_state_manager.deleteNode` and the editor's save (images and PDFs taken out of a note) go through it; `AttachmentStore.deleteIfUnreferenced` also looks at `trash_attachment`; `components/trash_page.dart` is the UI
  - `refactoring_service.dart` — move blocks to another note, promote blocks to a note, split a note, merge notes (FR-10.1 to FR-10.4), each one transaction returning an `undo` (FR-10.6); blocks keep their ids; `refactoring_events.dart` tells open editors to reload or close; UI: the tree button in `editor.dart`, the block context menu (`EditorBlock.onContextMenuItems`, `editor/refactor_action.dart`) and `editor/widgets/refactoring_dialogs.dart`
  - `pin_service.dart` — pinned notes and folders (FR-4.10), the `pinned` property; UI `components/pinned_section.dart` (row at the top of the home screen) and the pin button of `block_node_tile.dart`
  - `daily_note_service.dart` — the note of today (FR-4.11) in the `Journal` folder, title format in `shared_preferences` (settings menu of `home_app_bar.dart`), Ctrl/Cmd+D through `QuickNoteShortcut`
  - `template_service.dart` — templates (FR-6.7): notes of the `Templates` folder (`system = templates`); `createNote` copies blocks and user properties into a new note, `applyIn` fills `{{date}}` / `{{time}}` / `{{title}}`, also used by the daily note (template in `shared_preferences`); `templateTreeSql` keeps template to-dos out of `TaskService` and `TaskReminders`; UI `components/template_picker.dart` (page button of the FAB, settings menu)
  - `database/property_search.dart` — searchable properties (FR-2.9): `PropertySearch.noteIds` for the `key:value` filters (`models/property_filter.dart`) of the home search bar, `keys` / `existingKey` / `values` for suggestions; internal keys and template notes left out. `HomeStateManager` keeps the filters next to the tag filters
  - `database/note_aliases.dart` — aliases (FR-6.8): `NoteTitles.findNoteByTitle` and `LinkDatabase.getNoteIdsByTitles` resolve them, so titles and aliases share one name space; UI `components/note_properties_sheet.dart` (sliders button of the editor), which also edits the user's properties (FR-2.9)
  - `note_sections.dart` — the headings and the blocks under a heading of a saved note: links to a heading (FR-5.15) and previews (FR-5.16)
  - `global_capture.dart` — the global capture shortcut and the tray (FR-9.9): `GlobalCapture.current` (desktop only, set in `main.dart`), shortcut and tray setting in `shared_preferences`, `CaptureStatus` shown in `components/global_capture_settings.dart` (settings menu, with `HotKeyRecorderDialog`); `onCapture` is set by `home.dart` (quick note), `blocked` by the app lock. on Linux the app is a single instance and `cephal --capture` (the fallback for Wayland desktops without global shortcuts, `fallbackCommand`) reaches it through `GApplication` actions and the `cephal/capture` channel of `linux/runner/my_application.cc`; `native_capture_backend.dart` is the system side (`hotkey_manager` 0.4, `tray_manager` 0.9 on the nativeapi core, built by a native-assets hook, the first build or test run takes minutes; `window_manager` for show / hide / prevent close); tests use a fake `CaptureBackend`
  - `full_screen.dart` — full screen on desktop (`window_manager`) for the focus mode (FR-3.27)
  - `app_lock_service.dart` — app lock (FR-11.11): code hash (PBKDF2) and settings in `flutter_secure_storage`, delay, wait after wrong codes, biometrics (`local_auth`); `AppLockService.current`; UI `components/app_lock_gate.dart` (`MaterialApp.builder`, lock screen over everything, lifecycle) and `components/app_lock_settings.dart` (settings menu). Android: `MainActivity` is a `FlutterFragmentActivity` with a `cephal/secure_window` channel (FLAG_SECURE); Linux builds need `libsecret-1-dev`
  - Voice notes (FR-9.7): `lib/voice/` — `wav.dart` (`WavWriter`, `WavAudio`: 16 kHz mono 16-bit, the wave's peaks), `voice_recorder.dart` (`VoiceRecorder.create`, `MicrophoneRecorder` on `record`'s PCM stream), `transcriber.dart` (`Transcriber.current`, `WhisperTranscriber`: `whisper_ggml`, model `ggml-base-q5_1.bin` pinned in `<db dir>/models/whisper-base-q5_1/` through `ModelStore`), `transcript.dart` (paragraphs at pauses), `voice_note_service.dart` (the note: title, `BlockType.audio`, the transcript as paragraphs), `audio_playback.dart` (`AudioPlayback.create` on `audioplayers`); UI `components/voice_note_sheet.dart`, `components/voice_settings.dart` (settings menu: the speech model's download and deletion) (add button; `recordInto` from the editor's floating microphone button (`RichTextEditorState.recordVoiceHere`) and the `/` menu's "Voice recording", `RichTextEditorState.insertVoiceRecording` puts the audio block and the transcript after the current block) and `editor/blocks/audio.dart` (`AudioCard`). Tests replace the recorder, transcriber and player with fakes. Linux: recording needs `parecord` (`pulseaudio-utils`) at run time, playback `libgstreamer1.0-dev` and `libgstreamer-plugins-base1.0-dev` to build
  - `media_indexer.dart` — background OCR (`ocr_service.dart`: ML Kit mobile, Tesseract desktop) and PDF text extraction (`pdfrx`: PDFium in its own worker isolate; tests set `MediaIndexer.initializePdf = pdfrxInitialize`), a file's name and the text of `.txt` / `.md` / `.csv`; the text is stored in `block_property` and the full-text index

- **`client/lib/graph/`** — graph views (FR-8.x), drawn by the app, no library
  - `graph_model.dart` (`NoteGraph`, `GraphNode` note or tag, id `tag:<tag>` for tags; `GraphEdge` link / reference / tag), `graph_service.dart` (`GraphService.local`: links and references walked both ways, one or two levels, tags shown but not walked; `GraphService.global` with `GraphFilter`, sampled above `sampleSize` (500) nodes, templates left out). Both work in SQLite in temporary `graph_*` tables inside one transaction, with `CROSS JOIN` to fix the join order (temporary tables have no statistics); only the nodes drawn come back to Dart
  - `force_layout.dart` — `ForceLayout.run` (Fruchterman–Reingold, deterministic, a fixed centre, starts from the previous places), `compute` runs it in an isolate (FR-8.5); `graph_parts.dart` — `layoutInputFor`, the kind chips and the selection card
  - `graph_view.dart` — `GraphView` (custom painter, pan / pinch / wheel zoom, tap to select, hover, animated moves; `GraphViewState.screenPositionOf` for tests); `local_graph_page.dart` — `LocalGraphPage`, opened by the hub button of the editor; `global_graph_page.dart` — `GlobalGraphPage` (filters, sampled count), opened from the home menu and the sidebar; tests pass `layout:` to run the layout inline
- **`client/lib/query/`** — query blocks and boards (FR-8.6, FR-8.8): `query_syntax.dart` (`ParsedQuery.parse` / `tryParse`: GitHub's search syntax, terms ANDed, `-` exclusion, `OR` binding tighter than spaces, parentheses, `>` `>=` `<` `<=` and `a..b` / `a..*` on dates, numbers and property values, `30d`; `is:` / `due:` choose notes, tasks or blocks; options `sort:` / `limit:` / `view:` / `group:` / `show:` at the top level only; a `QueryError` with its kind, shown by `queryErrorText` in `editor/blocks/query.dart`), `query_engine.dart` (`QueryEngine(db).run`: loads every note, every to-do or the blocks the words and tags found, reads once what each term needs, then tests the items in Dart; a tag holds for the blocks nested under it and, on a title, for the whole note; the own note and templates left out), `query_completion.dart` (`CompletionSlot.at`: the word under the caret, read as the parser reads words; `QueryCompletion.suggest`: tags, the query's words, property keys and values, `is:` / `due:` / `sort:` values, folders for `in:`, from a `CompletionSource`, faked in tests; `apply`). `query_board.dart` (boards, FR-8.8: `QueryBoard.build` turns a result into `BoardColumn`s of `BoardCard`s by the query's `BoardGroup` (`PropertyGroup`, `StateGroup`, `DueGroup`, `TagGroup`), `move` writes a card's move into its note and returns its undo, `BoardLayout` is the order of columns and cards, kept in the query block's internal property `board_layout` once the block is saved). UI `editor/blocks/query.dart` (`QueryBlockView`: the block's field, the suggestions under it (arrows, Enter / Tab, Escape through `EditorBlock.onViewKey`, which a block's view gets before the editor), then the list or the board, refreshed on typing, `NoteSavedEvents` (emitted by the editor's save), `RefactoringEvents`, `SyncEvents`, `BlockTextEvents`; a card moved saves the open editors first and shows an Undo) and `editor/blocks/query_board_view.dart` (`QueryBoardView`: columns scrolling sideways, `Draggable` on desktop, `LongPressDraggable` on phones)
- **`client/lib/spell/`** — spell check (FR-3.25): `spell_checker.dart` (`SpellChecker.instance`: every chosen language at once, a word known in any is correct; personal dictionary and settings in `shared_preferences`; `useForTesting`), `spell_words.dart` (the words checked: not code, links, tags, references, URLs, words with digits; French elisions and hyphens), one `SpellBackend` per platform: `hunspell_backend.dart` (Linux, FFI to the system's `libhunspell` in a background isolate, dictionaries from `assets/dictionaries/` then `/usr/share/hunspell`, `CEPHAL_DICT_DIR` for tests), `channel_backend.dart` (macOS `NSSpellChecker` in `macos/Runner/MainFlutterWindow.swift`, Windows `ISpellChecker` in `windows/runner/spell_check_channel.cpp`, channel `cephal/spellcheck`), `mobile_backend.dart` (Android / iOS through Flutter's spell check channel). The editor draws the mistakes itself (`CustomTextController.misspelled`, wavy line): Flutter's `spellCheckConfiguration` would draw the text without the inline styles. Corrections and "Add to dictionary" are in the block's menu; settings in `components/spell_settings.dart`. Widget tests get no checker unless they set one
- **`client/lib/semantic/`** — semantic search (FR-7.8 to FR-7.14), off by default
  - `bert.dart` (bge-micro forward pass in plain Dart, SIMD, checked equal to onnxruntime), `safetensors.dart` (weights, F16 / F32), `wordpiece.dart` (BERT uncased tokenizer), `semantic_text.dart` (text as the model reads it)
  - `embedder.dart` — `LocalEmbedder` (same isolate, tests and tools) and `IsolateEmbedder` (the app: a long-lived background isolate)
  - `model_store.dart` — the model download (`model.safetensors` + `vocab.txt` from huggingface.co, pinned commit, SHA-256 checked, `<db dir>/models/bge-micro-v2/`)
  - `semantic_index.dart` — `SemanticIndex.instance`: tables `block_embedding` (one int8 vector per text block) and `note_embedding` (mean per note, kept in memory for search), `update` (incremental, background, after each save and home refresh), `search`, `related`, `enable` / `disable` (setting `semantic.enabled`, off deletes the vectors); `vectors.dart` (quantize, dot)
  - `services/hybrid_search.dart` — the home search merges keyword and semantic results by reciprocal rank fusion (`HybridSearch.fuse`, one result per note); `HomeStateManager.hybridResults` is null while semantic search is off
  - UI: `components/semantic_settings.dart` (settings menu), `components/semantic_match_tile.dart` (a match with its closest passage and %), `components/hybrid_result_tile.dart` (a hybrid result with its "Words" / "Meaning" / "Words + meaning" label), `components/related_notes_panel.dart` (editor), the semantic section of `editor/widgets/link_search_overlay.dart`
  - Tests with the real model run when `CEPHAL_MODEL_DIR` holds `model.safetensors` and `vocab.txt`; `test/benchmark/` (tag `benchmark`) needs `CEPHAL_BENCH_DIR` (50 000 Wikipedia notes and their vectors, made by `client/tool/benchmark/`; last report in `docs/benchmarks/50k-notes.md`)

- **`client/lib/sync/`** — sync (FR-12.x, design in `docs/SYNC_DESIGN.md`, built one step of its §11 at a time; steps 1 to 6 and 8 done: the app syncs once a device is paired)
  - `text_crdt.dart` (`TextCrdt`: `edit` by diff, `merge`, `encode`), `fugue_text.dart` (`FugueText`, our Fugue: one node per code point, runs in the encoding, `initialState` for text that existed before sync, ids from its SHA-256), `text_diff.dart` (`TextDiff`, code points, Myers capped at 400 edits)
  - `stamp.dart` (`Stamp`: `<millis>-<counter>-<replica>`, compared as strings; `Hlc`), `sync_schema.dart` (the side tables of §8.1 and the **triggers** on `block`, `block_content`, `block_property` that fill `sync_dirty` / `sync_dirty_property` while sync is on: no write site calls the recorder), `sync_recorder.dart` (`SyncRecorder.of(db)`: `enable` (§8.2), `flush` (stamps what changed since it was last recorded, at the time of the write), `afterRestore` (called by `BackupService.restore`, §8.3), `mismatches` for tests; `ContentKind`: text CRDT, plain value for folders / media / bookmarks, none for notes; a deleted block keeps its `block_clock` row, `dead`, with its text state and properties)
  - `sync_changes.dart` (`SyncChanges.collect(db, peerVector)`: every block, property and tombstone the peer lacks, a tombstone with its block's last state, a block with all its properties; `coveredBy`, `knownToDelete`), `sync_applier.dart` (`SyncApplier.of(db)`: `vector`, `changesFor`, `apply` in one transaction (flush first, merge by the rules of §5, then fixes written as local changes: system folders folded, cycles broken, note titles, duplicate titles renamed by the device that made the later note, derived rows rebuilt, a `before-sync` version of each note touched), `repairOrphans` after a session; nested blocks: `_repairNesting` (nesting design §8.3: a cycle's last-moved block goes to `cycleParent` then a recovered note, children under a title or a media block move out), protocol 3 since nesting; `SyncEvents` with `RemoteChanges`)
  - `attachment_files.dart` (`AttachmentFiles`: the files of live image / PDF / file blocks not on disk, serving one (safe references used by a block or the trash only, hash cached in `attachment_meta`), receiving one in `<db dir>/.sync_partial/`, resumed, moved into place once the SHA-256 matches, `AttachmentStore.arrived`); `components/attachment_presence.dart` shows "Waiting for sync" until then
  - `background_sync.dart` — sync in the background on phones (§7.4, step 7): `BackgroundSync.attach` (from `main.dart`: schedules the `workmanager` task `fr.cephal.cephal.sync` while a device is paired, answers a run in the same process through `IsolateNameServer`), `callbackDispatcher` / `run` (a service of its own, `createKey: false`), `runWith` (one session with each paired device found within the budget; tested in `test/sync/background_sync_test.dart`); iOS side in `AppDelegate.swift` and `Info.plist`
  - `net/` — the transport (§7): `noise.dart` (Noise `XX` / `KK`, X25519, ChaCha20-Poly1305, SHA-256 on `cryptography`), `secure_channel.dart` (`SecureChannel.connect` / `accept`: cleartext preamble as prologue, frames of 64 KB, a session message in several), `wire.dart` (binary messages, `Wire.batches`), `device_identity.dart` (`DeviceIdentity`: the key pair in `KeyStore`, `SecureKeyStore` = `flutter_secure_storage` with a file fallback, `MemoryKeyStore` for tests; `deviceIdOf`, `pairingCode`), `sync_peers.dart` (`sync_peer` rows), `sync_session.dart` (`SyncSession.run`: hello, batches both ways, done, then the attachment files one direction at a time), `discovery.dart` (`BonsoirNetworkDiscovery`, `LocalDiscovery` for tests), `sync_service.dart` (`SyncService.instance`, set in `main.dart`: server socket, discovery, `Pairing`, sessions on appearance / every 30 s while dirty / `syncNow`; runs only once a device is paired or while the pairing page is open). UI `components/sync_devices_page.dart` (settings menu "Devices and sync"; renames this device, `net/device_name.dart`, and a paired one) and `components/sync_status.dart` (`SyncService.status` on the home screen: narrow bar icon, side menu entry, once a device is paired); `HomeStateManager` refreshes on `SyncEvents`. `tool/sync_peer/main.dart` runs one device of a two-process check with real mDNS
  - Tests: `test/sync/sync_recorder_test.dart` (real services, then `mismatches` empty), `test/sync/sync_applier_test.dart` (one scenario per rule of §5, two databases), `test/sync/sync_convergence_test.dart` (three replicas, random changes and syncs, then equal; `CEPHAL_SYNC_FUZZ_ROUNDS`, `CEPHAL_SYNC_FUZZ_SEED`, `CEPHAL_SYNC_FUZZ_DUMP=<block id>` traces one block), `test/sync/sync_harness.dart`, `test/sync/noise_test.dart` (cacophony vectors), `test/sync/session_test.dart` (pairing, refusals, sessions over loopback sockets, a cut session), `test/sync/sync_service_test.dart` (two services in one process), `test/sync/attachment_sync_test.dart` (files across a session, resumed, wrong hash, unsafe references), `test/sync/text_crdt_test.dart` (convergence property test, `CEPHAL_FUZZ_ROUNDS` for more seeds than the 300 of CI); `test/benchmark/text_crdt_benchmark_test.dart` and `sync_recorder_benchmark_test.dart` (tag `benchmark`, `CEPHAL_BENCH_DIR`; report in `docs/benchmarks/crdt-spike.md`); `sync_applier_benchmark_test.dart` (first sync of 50 000 notes, a session after one edit; report in `docs/benchmarks/sync-merge.md`)

- **`client/lib/repositories/block_repository.dart`** — database abstraction used by the home screen

- **`client/lib/editor/`** — Rich text editor
  - `editor.dart` — `Editor` page; title field; persists on back navigation via `PopScope`; the AppBar is empty (the old formatting toolbar was removed). With `pane:` it is one of the two notes of `note_panes.dart` (FR-4.12): no `PopScope` (the panes page saves both), a compact bar, links open in its pane, Ctrl/Cmd+click beside
  - `note_panes.dart` — `NotePanes`, two notes side by side on windows ≥ 1100 px, `PaneHost`; `open_editors.dart` — `OpenEditors` (the editors open, the one in front, `saveOthers` before a refactoring); `components/open_beside_menu.dart` the right-click "Open beside"
  - `rich_text_editor.dart` — `RichTextEditor`; owns the list of `EditorBlock`, handles Enter/Backspace, reorder via `ReorderableListView`, `[[` link overlay and link rendering
  - `editor_block.dart` — UI wrapper for one block; `CustomTextController`, `FocusNode`, formatters; URL detection converts the block to `webbookmark`
  - `blocks/` — per-type renderers: `text`, `bookmark` (`AnyLinkPreview`), `image`, `document` (PDF card), and the `block` dispatcher
  - Autocomplete overlays (`[[`, `((`, `#`, `/`) live in an `OverlayEntry` wrapped in a `TextFieldTapRegion` (a click on them does not unfocus the field) and close when their block loses the focus (`_closeOverlaysOf`); inserting a link / reference / tag also replaces the rest of the word or `[[..]]` after the cursor
  - Nesting (FR-3.28, `docs/NESTING_DESIGN.md` §4): `editorBlocks` stays one flat list in document order; `EditorBlock.depth` comes from each block's `parentId` (`_computeDepths`), drawn by `blocks/block.dart` (`maxDrawnDepth`); `indent` / `outdent` (Tab, Shift+Tab, the block's menu), `_newBlockParent`, `_handChildrenTo` (delete and merge never drop children), `_restructure` (one undo step, orders normalized per sibling group in `_structureChanged`). Folding (FR-3.29): `_folded` / `_foldEnd` / `_computeFolds`, the list shows `_visibleBlocks`; saved by `editor.dart` as the internal property `collapsed` (`foldChanges` / `foldsSaved`); `_reveal` unfolds
  - Moving blocks (FR-3.4, FR-3.19): Ctrl/Cmd+Shift or Alt+Shift with an arrow (`RichTextEditorState.moveBlock`, among siblings with the subtree, out to the parent's level at the ends); dragging a block by its handle shows `widgets/block_drop_targets.dart` (`BlockDropOverlay` over the editor body, `BlockDragController` told by the list's `onReorderStart` / `onReorderEnd`): dropped on a note, the page moves it with `RefactoringService.moveBlocks`
  - Outline (FR-4.13): `note_outline.dart` (`NoteOutline`, a `ChangeNotifier` owned by `editor.dart`, kept up to date by `RichTextEditorState`: headings, the one above a reading line); `components/note_outline_panel.dart` (side panel from `NoteOutlinePanel.sideMinWidth`, a sheet from the bar below). `RichTextEditorState.scrollToBlock` brings a block to the top; `Editor` takes `scrollToBlockId` (references, backlinks) and `scrollToHeading` (`[[Note#Heading]]`, FR-5.15, split by `BlockParser.splitLink`; a missing heading is drawn with a dashed red line, `CustomTextController.brokenHeadingLinks`)
  - Link preview (FR-5.16): `widgets/link_preview.dart` (`LinkPreviewCard`, `LinkPreviewPopup` that follows the pointer, `LinkPreviewHover` for backlinks); `RichTextEditorState.linkAtPoint` finds the `[[link]]` under the mouse from the field's `RenderEditable`; on phones, "Preview the note" in the block's menu
  - Focus mode and counts (FR-3.27): `Editor._setFocusMode` (no bar, no panels, 720 px of text, full screen on desktop; F11, Ctrl/Cmd+Shift+Enter, Esc), counts by `utils/text_stats.dart`, also in the properties sheet
  - `widgets/link_search_overlay.dart` — `[[` autocomplete overlay (after `Title#`, the headings of that note); `block_search_overlay.dart` — `((` block search; `transclusion_card.dart` — a block that is only `((id))`, editable, edits the original
  - Sync (design §5.7): `_onRemoteChanges` (`SyncEvents`) merges a change from another device into the open note in memory (`_rebase`: three-way text merge by `sync/text_merge.dart`, `RichTextEditorState.applyRemote` keeps fields and caret); `utils/block_orders.dart` gives new orders to as few blocks as possible
  - Undo / redo (FR-3.6): `note_history.dart` (`NoteHistory`, a `ChangeNotifier` owned by `editor.dart` for the bar's buttons) keeps snapshots of the note's blocks; `RichTextEditorState` reports changes in a microtask after each edit (`_observeSoon`), so that Enter's cut and new block are one step; `undo` / `redo` rebuild the blocks by id (`_restore`); Ctrl/Cmd+Z, Ctrl/Cmd+Shift+Z, Ctrl+Y in `_onCommandKey`. Changes from elsewhere go through `_changeQuietly`; images / PDFs removed are deleted on dispose (`_releaseUnusedFiles`)
  - Find and replace (FR-3.23): `find_replace.dart` (matches, replace, pure text), `widgets/find_replace_bar.dart` (the bar, opened by Ctrl/Cmd+F or the search button of `editor.dart`); `RichTextEditorState.find` / `showFound` / `replaceFound` / `replaceAllFound` / `undoReplaceAll`; highlights drawn by `CustomTextController.setHighlights`; a replace all keeps a `before-replace` version first
  - Ctrl/Cmd+A (twice: text, then every block) and Ctrl/Cmd+C copy the note as Markdown; the key hook is `EditorBlock.onCommandKey`, handled in `RichTextEditor`, text built by `utils/markdown_exporter.dart`
  - `controllers/custom_text_controller.dart` — `TextEditingController` with header state and link styling
  - `slash_commands.dart` + `widgets/slash_menu_overlay.dart` — the `/` menu; `formatters/block_kind.dart` — `> `, `1. ` and three-backtick shortcuts (`KindState`). `EditorBlock.setType` changes a block's type and keeps the header / list / kind states in step. Code blocks switch every other shortcut and the tag / link / reference indexing off
  - `formatters/paste.dart` — `PasteFormatter` spots pasted Markdown (two or more characters at once that parse as more than a plain paragraph) and calls `EditorBlock.onMarkdownPaste`; `RichTextEditorState._pasteMarkdown` turns it into blocks
  - Inline styles (FR-3.13): `utils/inline_styles.dart` reads `**bold**`, `*italic*` and `` `code` `` (markers kept in the text, drawn faint by `CustomTextController`) and toggles them for Ctrl/Cmd+B / I / E (handled in `RichTextEditor._onCommandKey`); also `~~strikethrough~~` and `==highlight==` (Ctrl/Cmd+Shift+X / H) and named links `[text](https://…)` (FR-3.26): the link's `[` and `](url)` are drawn too small to see unless the focused caret is inside (`CustomTextController.focused`), Ctrl/Cmd+click (a tap on mobile) opens it from `blocks/text.dart`, and `PasteFormatter` turns a URL pasted over a selection into one
  - Backspace at the start of a block on iOS (#164): the keyboard sends nothing there, so while the caret stands at the start of a focused block its field begins with a zero-width sentinel (`formatters/empty_backspace.dart`), whose deletion `EmptyBackspaceFormatter` reports (an empty block goes, another merges into the one above); the rest of the editor reads `EditorBlock.text` / `selection` / `value` and moves the caret with `EditorBlock.selection =`, never through `controller`, which may hold it; `CustomTextController` draws the text without it
  - `formatters/` — `atom_delete.dart` (Backspace/Delete removes a link or reference as a unit), `header.dart` (`# `, `## `, `### `), `list.dart` (`- `), `enterkey.dart` (Enter creates a block)

- **`client/lib/components/`** — Shared UI widgets
  - `home_app_bar.dart`, `breadcrumb.dart`, `breadcrumb_item.dart` — app bar and folder breadcrumbs (drop targets, root with a home icon, long paths folded into a `…` menu, only the last folder on a narrow bar); `showActions: false` leaves the bar with the breadcrumb only; on narrow windows the bar keeps today's note and tasks and puts the rest in a "More" `MenuAnchor`
  - `home_sidebar.dart` — the foldable menu at the left of the home screen on windows at least `HomeSidebar.minWidth` (840) wide (FR-14.4); it holds the bar's actions, `home.dart` picks one or the other with `HomeSidebar.fits`
  - `block_list_view.dart`, `block_node_tile.dart` — home list / grid (empty folder message); every tile has a `TileBadge` (tinted icon: folder amber, PDF red, note neutral) and pin / delete buttons shown on hover (always on phones); bookmark → `AnyLinkPreview`
  - `move_dialog.dart` — "Move to…" of a home tile (its right-click menu, `OpenBesideMenu.onMove`), a folder picker; dragging onto a parent folder goes through the breadcrumb, which the bar expands during a drag (FR-4.3)
  - `swipe_back.dart` — `SwipeBack`: a swipe right over the home list (finger, or two fingers on a trackpad) goes up one folder (FR-4.4); a tile that drags at once on touch would take the swipe, so on Android / iOS every home tile drags after a long press
  - `search_bar.dart`, `search_results.dart`, `search_result_tile.dart` — full-text search UI (the bar takes a `focusNode`: Ctrl/Cmd+F; excluded chips crossed out). The bar's text is read by `utils/search_tokens.dart` (chips: `#tag`, `-#tag`, `key:value` with a `-` or a comparison, `chipAllowed`: none after `OR` or in an open parenthesis) and `utils/search_syntax.dart` (FR-8.6: `-word`, phrases, `OR`, parentheses, `created:` / `modified:` read as a `ParsedQuery` of notes, run by `QueryEngine` in `HomeStateManager._filteredNoteIds`; `wantedWords` go to `searchBlocks(any: true)`; the query's own words and keys no note uses stay text)
  - `note_switcher.dart` — Ctrl/Cmd+K, go to a note by title or alias (`NoteSwitcherSearch.find`); `shortcuts_help.dart` — the list of shortcuts (Ctrl/Cmd+/, settings menu). The app-wide keys are `QuickNoteShortcut`s (`services/quick_note_shortcut.dart`, `when:` leaves a key to the page on top) attached in `home.dart`
  - `fab.dart` — the add button (tap: quick note; long press or right click: a note in the folder shown) and the microphone button above it (voice note)
  - `folder_creation_dialog.dart`, `pdf_viewer_page.dart`, `block_tile.dart`
  - `draggable_block_tile.dart` — empty file

- **`client/lib/l10n/`** — translations: `app_en.arb` (template) and `app_fr.arb`, `AppLocalizations` generated by `flutter gen-l10n` (config in `client/l10n.yaml`, runs on `flutter pub get`/build). Read strings with `AppLocalizations.of(context)`; add every new user-facing string to both ARB files. `LocaleProvider` keeps the user's language choice (`shared_preferences`; null follows the system). The app and the tests that build a `MaterialApp` use `localizationsDelegates: appLocalizationsDelegates` (`lib/l10n/app_delegates.dart`), never the generated `AppLocalizations.localizationsDelegates`: Flutter 3.50's generator still lists the `flutter_localizations` delegates, not the `material_ui` / `cupertino_ui` types the widgets look up (the `header` of `l10n.yaml` silences its deprecation)
- **`client/lib/theme/`** — `ThemeProvider` (`ChangeNotifier`) + `AppTheme` (`theme_config.dart`): one hand-tuned `ColorScheme` per theme (deep green on warm paper, amber for folders) and the component themes built from it; widgets read colors from `Theme.of(context).colorScheme`, never hard-coded black / white / grey
- **`client/lib/home.dart`** — `HomePage`
- **`client/lib/main.dart`** — entry point; sqflite FFI setup for desktop; providers

- **`ia/`** — Python prototypes for local embeddings (ONNX models MiniLM and bge-micro). Not integrated in the app
  - `ia/voice_structuring/` — fine-tuning experiment: a small local model (Luciole-1B) turns a voice note's Whisper transcript into a structured note. `FORMAT.md` (format and rules), `gen/` (synthetic data by inverse generation: clean note → dictated → Whisper noise; held-out test split), `bench/` (OpenAI-compatible runner, per-task scorer, paired-bootstrap comparison, fake server), `prompt.py` shared by training and benchmark (stdlib Python only), `train/` (SFT with transformers + peft, merge, GGUF export, GPU-machine script, CPU smoke test; venv in `/data/cephal-ml/venv`), `tools/whisper_pauses.py`. The model deduces tags from a fixed list (`gen/content/tags.py`), no input tags. Two measured facts: Whisper base's timestamps do not show pauses (the audio must be cut at its silences, `FORMAT.md`), and llama.cpp tokenizes Luciole differently from Hugging Face (`train/check_tokenizer.py`: send token ids, `bench/run.py --hf-tokenizer`; `train/convert_luciole.py` exports the GGUF). Generated data lives in `data/` → `/data/cephal-ml/voice_structuring` (not in git); the examples (`examples/`) are kept out of `main`, on the branch `ml/voice-structuring-seed`
- **`server/`** — Go skeleton, not integrated

### Key Dependencies (pubspec.yaml)

- `sqflite` + `sqflite_common_ffi` — SQLite on mobile + desktop
- `path_provider` — the application support folder (desktop data folder, FR-11.12)
- `provider` — state management
- `uuid` — UUID v4 generation
- `any_link_preview` — web bookmark preview
- `url_launcher` — open links in the browser
- `desktop_drop` — drop Markdown files on the home screen (desktop)
- `file_picker` — image and PDF picking
- `pdfrx` (MIT, on PDFium, BSD-3-Clause) — in-app PDF viewer (mobile; desktop opens the system viewer) and PDF text extraction; PDFium comes as a native asset of `pdfium_dart`, downloaded by its build hook (also for `flutter test`)
- `share_handler` — receive shared content from the OS (Android; iOS needs a Share Extension)
- `flutter_localizations` + `intl` — translations; `shared_preferences` — saved language
- `quick_actions` — app-icon shortcut "New note" (quick capture)
- `flutter_secure_storage` + `local_auth` + `crypto` — app lock (FR-11.11)
- `flutter_local_notifications` (19.5) + `timezone` + `flutter_timezone` — task reminders (FR-3.22)
- `crypto` — SHA-256 of the downloaded embedding model and of the fetched dictionaries
- `bonsoir` — mDNS / DNS-SD discovery of the other devices (sync)
- `cryptography` — X25519, ChaCha20-Poly1305, HMAC for the Noise handshake (sync)
- `flutter_secure_storage` — the device's private key (sync; libsecret on Linux)
- Flutter 3.50.1, pinned in CI (`flutter-version`): upgrade the CI pin with the SDK; widgets come from `package:material_ui/material_ui.dart` (and `cupertino_ui`), never the deprecated `package:flutter/material.dart` / `cupertino.dart`
- `window_manager` (0.5) — full screen of the focus mode on desktop; show, hide and prevent close for the tray (FR-9.9)
- `hotkey_manager` (0.4) + `tray_manager` (0.9) — global capture shortcut and tray icon (FR-9.9); Linux builds need `libgtk-3-dev`, `libx11-dev`, `libxi-dev`
- `workmanager` (0.10) — background sync on Android (WorkManager) and iOS (`BGAppRefreshTask`)
- `google_mlkit_text_recognition` — OCR on Android/iOS
- `record` (7) + `audioplayers` (6) + `whisper_ggml` (2, whisper.cpp built from source by CMake, brings `ffmpeg_kit_flutter_new_min` on mobile) — voice notes (FR-9.7)
- `open_filex` — opens a file block with the system's app on Android / iOS (its media permissions are removed in `AndroidManifest.xml`)

### State Management

- **Provider** (`ChangeNotifier`): `ThemeProvider` and `HomeStateManager`; `NavigationService` and other services are provided alongside
- Database singletons are reached through `BlockRepository` and services
- Editor state is local `StatefulWidget` state inside `RichTextEditor`

### Database Schema (SQLite, version 14)

- `block` (id, parent_id, type, order, created_at, updated_at)
- `block_content` (id, block_id, content, timestamps)
- `block_content_fts` — FTS5 virtual table over block content, queried with bm25 weighted by block type
- `links` — resolved `[[Note]]` links between blocks and notes, indexed by source block and by target note (version 12, for backlinks and the graph)
- `block_tags` (block_id, tag) — index of the `#tags` in each child block; rebuilt on save, the block text is the source of truth
- `block_references` (source_block_id, target_block_id) — index of the `((block-id))` in each block; rebuilt on save, no foreign key on the target so a reference outlives it (shown as "Deleted block")
- `trash_item` (id, block_id, parent_id, parent_type, block_order, type, title, place, block_count, deleted_at, payload JSON) and `trash_attachment` (item_id, reference) — the trash (FR-2.13): deleting writes the subtree into `payload` and removes it from the live tables, so no other query knows about the trash; restore writes it back; items are erased after 30 days
- `note_version` (id, note_id, created_at, title, block_count, reason, content_hash, payload gzip JSON) — version history of notes (FR-2.14): the editor's save stores the note as it was before the save, throttled to 5 minutes; kept 30 days, at most 200 per note
- `block_embedding` (block_id, note_id, hash, scale, vector int8 BLOB, updated_at) and `note_embedding` (note_id, scale, vector, blocks) — semantic index (FR-7.8), foreign keys to `block` with `ON DELETE CASCADE`; derived from the text, empty while semantic search is off
- `block_property` (id, block_id, key, value, timestamps) — `system = inbox` / `journal` / `templates` marks the Inbox, Journal and Templates folders, `extracted_text` holds OCR / PDF text, `pinned` the place of a pinned item (FR-4.10), `daily` the day of a daily note (FR-4.11), `aliases` a JSON list of a note's other names (FR-6.8), `collapsed` a folded block (FR-3.29), `board_layout` the order of a board's columns and cards on its query block (FR-8.8); other keys are the user's, edited in the property panel (FR-2.9). Properties travel with the trash and `cephal.json`

- Sync (version 13, `block_clock.dead` and `created_at` in 14, `lib/sync/sync_schema.dart`, empty while sync is off): `sync_meta` (replica id, HLC), `sync_vv`, `block_clock`, `block_text`, `property_clock`, `sync_tombstone`, `sync_rename`, `sync_peer`, `attachment_meta`, `sync_dirty`, `sync_dirty_property`, and triggers on `block`, `block_content`, `block_property`. A new table written by the app that must sync needs its own triggers

Migrations are additive.

## Roadmap

See `TODO.md` for the full, requirement-by-requirement status. Order decided on 2026-11-23: data safety (trash, automatic backup, version history), tasks, comfort (find and replace, pins, daily note, aliases), finish export / import, graph views, semantic search, CRDT then P2P sync. Protection (app lock) was postponed to later on 2026-11-25. The writing-comfort items (FR-3.25 to FR-3.27, FR-4.13, FR-5.15, FR-5.16) are done; next is the sync. On 2026-11-25 new features were specified (FR-3.25 to 3.27, FR-4.12 to 4.14, FR-5.15, FR-5.16, FR-7.15 to 7.17, FR-9.9 to 9.12): the writing-comfort ones come before sync, the rest after (`TODO.md` §0); the sync design is accepted in `docs/SYNC_DESIGN.md`. External links (FR-4.14) were postponed to later on 2026-12-01. On 2026-12-02 new features were specified and come first: nested blocks and folding (FR-3.28, FR-3.29, design in `docs/NESTING_DESIGN.md`: `parent_id` alone is the tree, the note of a block found by recursive SQL), query blocks and boards (FR-8.6, FR-8.8), the calendar (FR-8.7), flashcards (FR-8.10, FR-8.11) and the canvas (FR-8.9), in that order (`TODO.md` §0 point 13).

## Important Conventions

- Block IDs are stable UUIDs generated once at creation — never regenerate them
- `EditorBlock` is a UI view, not a domain object — domain state lives in `BlockNode`
- Persistence happens on navigation back and after a 2 s pause (`_persistNote`); a save writes only the blocks that differ from what the editor last loaded or saved (`_baseline`, sync design §5.7), so tests that change a node in memory must change the database too
- The `order` field uses `double` to allow fractional ordering for drag-and-drop
- Note titles are meant to be unique (FR-2.6); links are stored as `[[Title]]` text, so renaming a note must rewrite them (FR-5.5)
- Spec and code are in English; the UI is French and English (see `lib/l10n/`), never hard-code a user-facing string
- License: AGPL-3.0-or-later (`LICENSE`), contributions under the CLA (`CLA.md`, `CONTRIBUTING.md`). A new dependency must be open source and AGPL-compatible; after a change of `pubspec.lock`, run `dart run tool/third_party_notices.dart` (from `client/`) to rewrite the package table of `THIRD_PARTY_NOTICES.md`
