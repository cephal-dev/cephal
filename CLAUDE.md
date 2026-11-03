# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Cephal** is a local-first, block-based personal knowledge management (PKM) app (similar to Notion/Obsidian). The Flutter client stores all data locally in SQLite. A Go backend skeleton exists in `server/` but is not yet integrated.

## Commands

### Flutter Client (primary development target)

```bash
cd client

# Install dependencies
flutter pub get

# Run the app
flutter run

# Run on a specific device
flutter run -d linux   # or windows, macos, chrome, etc.

# Build
flutter build linux    # or windows, macos, apk, ios

# Analyze/lint
flutter analyze

# Upgrade dependencies
flutter pub upgrade
```

### Go Server (skeleton, not yet integrated)

```bash
cd server
go run main.go
go build
```

### Tests

No test files exist yet. The test framework (`flutter_test`) is declared but unused.

## Architecture

### Core Concept: Block-First

Everything is a `Block`. Notes, folders, headings, paragraphs, images, and bookmarks are all blocks distinguished by their `BlockType`. Blocks form a tree via `parentId` — a note's children are its paragraph/heading/list blocks.

### Data Flow

```
SQLite (pkm_database.db)
  ↓
Database singletons (BlockDatabase, BlockContentDatabase)
  ↓
Domain models (Block, BlockContent, BlockNode)
  ↓
Editor (RichTextEditor → EditorBlock widgets)
  ↓
User types → CustomTextController updates BlockNode.blockContent
  ↓
On back navigation → _persistNote() → upsert to SQLite
```

### Key Layers

- **`client/lib/models/`** — Pure domain models, no Flutter deps
  - `Block` + `BlockType` enum (note, folder, paragraph, heading1-3, listItem, quote, code, image, webbookmark)
  - `BlockNode` — tree wrapper; `BlockNode.buildRootNodes()` converts flat DB list → tree; factory constructors `NoteFromScratch`, `paragraphFromScratch`
  - `BlockContent` — text content of a block (separate table for FTS support)
  - `BlockProperty` — key-value metadata (stub, unused)
  - `workspace.dart` — empty placeholder for future workspace features

- **`client/lib/services/`** — Data layer
  - `database/` — `BlockDatabase`, `BlockContentDatabase`, `BlockPropertyDatabase` — SQLite singletons (lazy-init via `instance`)
  - `factories/` — `BlockFactory`, `BlockContentFactory`, `BlockPropertyFactory`, `IdFactory` — create domain objects with defaults

- **`client/lib/editor/`** — Rich text editor
  - `editor.dart` — `Editor` page widget; manages title field, persists on back nav via `PopScope`; toolbar buttons (image, bullet, numbered list) are UI stubs with empty handlers
  - `rich_text_editor.dart` — `RichTextEditor` container; owns `List<EditorBlock>`, handles Enter/Backspace, drag-and-drop reorder via `ReorderableListView`, renders blocks with appropriate styles (including `AnyLinkPreview` for bookmarks)
  - `editor_block.dart` — UI wrapper for one block; holds `CustomTextController`, `FocusNode`, three formatters; URL detection auto-converts block to `webbookmark`
  - `controllers/custom_text_controller.dart` — extends `TextEditingController`; integrates with `HeaderState` to notify listeners on header changes
  - `formatters/header.dart` — `HFormatter` + `HeaderState`; detects `# `, `## `, `### ` prefixes
  - `formatters/list.dart` — `ListFormatter` + `ListState`; detects `- ` prefix for list items
  - `formatters/enterkey.dart` — `EnterKeyFormatter`; intercepts newline and calls callback to create new block

- **`client/lib/components/`** — Shared UI widgets
  - `block_node_tile.dart` — smart home list tile: folder → `ExpansionTile`, note → draggable `ListTile`, webbookmark → `AnyLinkPreview`
  - `block_tile.dart` — minimal tile for `Block` + `BlockContent` pairs
  - `draggable_block_tile.dart` — empty stub
  - `expendablefab.dart` — expandable FAB with animation (implemented but currently unused)

- **`client/lib/theme/`** — `ThemeProvider` (`ChangeNotifier`) + Material 3 theme config (light/dark)
- **`client/lib/home.dart`** — `HomePage`: root block list, note/folder creation, delete, theme toggle; search bar is UI-only (no implementation)
- **`client/lib/main.dart`** — entry point; sqflite FFI setup for desktop, Provider wrapping

### Key Dependencies (pubspec.yaml)

- `sqflite` + `sqflite_common_ffi` — SQLite on mobile + desktop
- `provider` — state management (ThemeProvider only)
- `uuid` — UUID v4 generation
- `any_link_preview` — web bookmark preview rendering
- `image_picker` — declared but not yet used

### State Management

- **Provider** (`ChangeNotifier`) used only for `ThemeProvider` (light/dark toggle)
- Database singletons accessed directly from widgets — no global app state yet
- Editor state is local `StatefulWidget` state inside `RichTextEditor`

### Database Schema (SQLite)

Three tables: `block` (id, parent_id, type, order, created_at, updated_at), `block_content` (id, block_id, content, timestamps), `block_property` (id, block_id, key, value, timestamps — data layer exists but nothing writes/reads yet). A virtual FTS5 table `blocks_content_fts` is created but not actively queried.

## Stubs / Not Yet Implemented

- Toolbar buttons (image, bullet list, numbered list) — empty `onPressed`
- Search bar on home screen — UI only
- `BlockProperty` — model + DB layer exists but nothing reads/writes
- FTS5 table — created but not queried
- `workspace.dart` — empty placeholder
- `draggable_block_tile.dart` — empty stub
- `expendablefab.dart` — implemented but not used anywhere

## Development Roadmap (plan.md)

Current status: **Step 8 partially complete** (CRUD persistence working, drag-and-drop reorder, auto-formatting).

**Next: Step 9** — Parsing & indexing layer:
- `[[note links]]`, `#tags`, `((block references))` parsing
- `LinkService`, `TagService`, `IndexService`
- New DB tables: `links`, `tags`, `note_tags`, `block_tags`

**Step 10** — Backlinks & block transclusion

See `plan.md` for full details and `FUNCTIONNAL_SPECIFICATION.md` for product vision.

## Important Conventions

- Block IDs are stable UUIDs generated once at creation — never regenerate them
- `EditorBlock` is a UI view, not a domain object — domain state lives in `BlockNode`
- Persistence happens on navigation back (`_persistNote`), not on every keystroke
- The `order` field uses `double` to allow fractional ordering for drag-and-drop
