# Cephal Development Plan

## Current Status: ✅ STEP 8 Complete

### Implementation Progress

- **✅ STEP 0-7**: Block editor foundation complete
- **✅ STEP 8**: Block CRUD + persistence + home screen fully working
- **❌ STEP 9**: Parsing & indexing layer (NEXT PRIORITY)
- **❌ STEP 10**: Backlinks & block references
- **❌ STEP 11+**: Advanced features

### What's Working Now

1. **Block-Based Editor**: Fully functional — block split (Enter), delete (Backspace at start), drag-and-drop reorder
2. **Formatting**: `# `, `## `, `### ` prefixes auto-convert to heading types; `- ` prefix auto-converts to list item (bullet); URL detection auto-converts block to webbookmark
3. **Web Bookmarks**: AnyLinkPreview renders in editor and home list
4. **Database Persistence**: SQLite storage, persisted on back navigation (PopScope); `parentId` preserved on save (notes inside folders stay inside folders)
5. **Domain Models**: `Block`, `BlockContent`, `BlockNode` (tree with `parentId`), `BlockProperty` (unused)
6. **Factory Pattern**: `BlockFactory`, `BlockContentFactory`, `IdFactory`
7. **Theme System**: Light/dark mode toggle via Provider
8. **Home Screen**:
   - Note and folder creation, list display with delete
   - Expandable folders (`ExpansionTile`) showing nested notes/sub-folders
   - Drag notes into folders, drag folders into sub-folders (cycle detection)
   - Drag notes/folders out of a folder back to root level (root DragTarget strip)
   - Full-text search (FTS5) with weighted results by block type (note title ×5 → paragraph ×1)

### Stubs / Not Yet Implemented

- Toolbar buttons (image, bullet list, numbered list) in `editor.dart` — no-ops
- `BlockProperty` — model + DB layer exist but nothing writes/reads properties yet

### What Needs Implementation

**Step 9 — Parsing & indexing:**
- Link parsing (`[[note links]]`)
- Tag parsing (`#tags`)
- Block reference parsing (`((block-id))`)
- Indexing service for search (leverage existing FTS table)
- `LinkService` for relationship management
- `TagService` for tag organization

**Following Steps (STEP 10):**
- Backlink computation and display
- Block transclusion system
- Reference tracking
- Backlink UI components

# STEP 0 — Freeze the current editor (baseline)

## What

- Treat your current editor as **working UI**
- No feature work until architecture is in place

## Why

You need a stable baseline to project domain concepts onto.

✔️ You already have:

- Block splitting
- Block deletion
- Header formatting
- Keyboard-driven UX

# STEP 1 — Define the domain models (FOUNDATION)

## What to introduce

Create **pure data models** (no Flutter, no controllers):

- `Note`
- `Block`

## Why

PKM requires **meaningful objects** that exist independently of the editor.

## Conceptual outcome

You move from:

```
UI owns data
```

to:

```
Domain owns data, UI reflects it
```

## Required fields (minimum)

### Note

- id
- title
- createdAt
- updatedAt

### Block

- id (stable UUID)
- noteId
- content (plain text)
- type (paragraph, h1, h2…)
- order
- createdAt
- updatedAt

🚫 No formatting logic here.

# STEP 2 — Introduce stable block identity

## What

- Generate block IDs **once**
- Persist them forever

## Why

Block identity is the backbone of:

- Block references
- Backlinks
- Transclusion
- Semantic indexing

## Conceptual change

You remove:

```
UniqueKey().toString()
```

And replace it mentally with:

```
block.id from the domain
```

The editor must never invent identity.

# STEP 3 — Make the editor consume domain blocks

## What

- `RichTextEditor`receives `List<Block>`
- It creates `EditorBlock` as **views**

## Why

UI must become a projection, not the source of truth.

## Conceptual flow

```
SQLite → Blocks → EditorBlocks → EditableText
```

Instead of:

```
EditorBlocks → text → lost on dispose
```

# STEP 4 — Synchronize editor changes back to blocks

## What

- Every text change updates the corresponding `Block.content`
- Header changes update `Block.type`

## Why

This makes your editor stateless in meaning.

## Conceptual shift

`TextEditingController` becomes a **buffer**, not storage.

# STEP 5 — Extract block creation & deletion into commands

## What

Move logic from:

- `_addBlockAfter`
- `_deleteBlock`

Into:

- `CreateBlockCommand`
- `DeleteBlockCommand`

## Why

Commands allow:

- Undo / redo
- Persistence
- Sync
- History tracking

## Conceptual flow

```
Key press → Command → Domain → UI update
```

# STEP 6 — Persist blocks in SQLite (LOCAL-FIRST)

## What

Introduce:

- SQLite database
- `blocks` table
- `notes` table

## Why

PKM data must:

- Survive restarts
- Be searchable
- Be indexable

## Important rule

Editor does not save.
Repository saves.

# STEP 7 — Make ordering explicit and persistent

## What

Add:

- `order` field to blocks

## Why

List index ≠ persistent order.

This enables:

- Drag & drop
- Block moves
- Reordering
- Cross-note transclusion

## Strategy

- Use integers or fractional ordering
- Never rely on UI index

# STEP 8 — Introduce a Note repository ✅ PARTIALLY COMPLETED

## What

- A NoteRepository
- CRUD operations for notes
- Load blocks by noteId

## Why

Notes become navigable entities.

This unlocks:

- Note linking
- Graph view
- Multiple open notes

## What's Done

✅ Basic NoteDatabase with CRUD operations
✅ BlockDatabase for block management
✅ Transactional note+block saving
✅ NoteFactory for note creation
✅ BlockFactory for block creation

## What's Next

❌ Linking system (wiki-style links, backlinks)
❌ Note navigation UI
❌ Graph view infrastructure
❌ Search and discovery features

# STEP 9 — Add a parsing & indexing layer ❌ NEXT PRIORITY

## What

Parse block content to extract:

- `[[note links]]` 
- `((block references))`
- `#tags` 

## Why

Links should not be resolved in the editor.

## Conceptual addition

```
Block content
  ↓
Parser
  ↓
Indexes (links, tags)
```

## Implementation Plan

### 1. Database Schema Updates
```sql
CREATE TABLE links (
  id TEXT PRIMARY KEY,
  source_note_id TEXT NOT NULL,
  target_note_id TEXT NOT NULL,
  source_block_id TEXT,
  link_type TEXT NOT NULL, -- 'reference', 'backlink', 'transclusion'
  created_at INTEGER NOT NULL,
  FOREIGN KEY (source_note_id) REFERENCES notes(id) ON DELETE CASCADE,
  FOREIGN KEY (target_note_id) REFERENCES notes(id) ON DELETE CASCADE
);

CREATE TABLE tags (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL
);

CREATE TABLE note_tags (
  note_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  PRIMARY KEY (note_id, tag_id),
  FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE,
  FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
);

CREATE TABLE block_tags (
  block_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  PRIMARY KEY (block_id, tag_id),
  FOREIGN KEY (block_id) REFERENCES blocks(id) ON DELETE CASCADE,
  FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
);
```

### 2. Core Classes to Implement

```dart
// BlockParser - Extracts links, tags, and references from block content
class BlockParser {
  static List<LinkReference> parseLinks(String content);
  static List<String> parseTags(String content);
  static List<BlockReference> parseBlockReferences(String content);
}

// LinkService - Manages note-to-note relationships
class LinkService {
  Future<void> createLink({required String sourceNoteId, required String targetNoteId, String? sourceBlockId});
  Future<List<Link>> getLinksForNote(String noteId);
  Future<void> deleteLink(String linkId);
  Future<void> rebuildAllLinks(); // Run on startup
}

// TagService - Handles tag management
class TagService {
  Future<Tag> createOrGetTag(String tagName);
  Future<void> addTagToNote({required String noteId, required String tagName});
  Future<void> addTagToBlock({required String blockId, required String tagName});
  Future<List<Tag>> getTagsForNote(String noteId);
  Future<List<Tag>> getTagsForBlock(String blockId);
  Future<List<Note>> getNotesByTag(String tagName);
}

// IndexService - Maintains search indexes
class IndexService {
  Future<void> indexNote(Note note);
  Future<void> indexBlock(Block block);
  Future<void> rebuildAllIndexes();
  Future<List<SearchResult>> search(String query, {List<String>? tags, DateTimeRange? dateRange});
}
```

### 3. Editor Integration

- Add link autocomplete when typing `[[`
- Show tag suggestions when typing `#`
- Visual indicators for detected links and tags
- Real-time parsing as user types

### 4. UI Components

- Tag filter sidebar
- Linked notes panel
- Search interface with filters
- Link creation dialog

## Estimated Time: 2-3 weeks

# STEP 10 — Implement backlinks & block references ❌ AFTER STEP 9

## What

- Backlinks computed from indexes
- Block references resolved at render time

## Why

This is core PKM functionality.

## Outcome

- Click a block → see where it’s referenced
- Embed blocks inside other notes

## Implementation Plan

### 1. BacklinkService
```dart
class BacklinkService {
  Future<List<Backlink>> getBacklinksForNote(String noteId);
  Future<List<Backlink>> getBacklinksForBlock(String blockId);
  Future<void> rebuildAllBacklinks(); // Run on startup and after major changes
}

class Backlink {
  final String id;
  final String sourceNoteId;
  final String sourceNoteTitle;
  final String? sourceBlockId;
  final String? sourceBlockContent;
  final String targetNoteId;
  final String? targetBlockId;
  final BacklinkType type; // reference, transclusion, mention
  
  Backlink({...});
}
```

### 2. Block Reference System
```dart
// Add to BlockParser
static List<BlockReference> parseBlockReferences(String content) {
  // Extract ((block-id)) references
  final regex = RegExp(r'\(\(([a-f0-9-]+)\)\)');
  // Return list of BlockReference objects
}

// Block transclusion component
class BlockTransclusion extends StatelessWidget {
  final String blockId;
  
  const BlockTransclusion({required this.blockId});
  
  @override
  Widget build(BuildContext context) {
    // Fetch and display the referenced block
    // Show loading/error states
    // Provide navigation to source
  }
}
```

### 3. UI Integration
```dart
// BacklinkPanel widget
class BacklinkPanel extends StatelessWidget {
  final String noteId;
  
  const BacklinkPanel({required this.noteId});
  
  @override
  Widget build(BuildContext context) {
    // Show backlinks for this note
    // Group by source note
    // Show context around each reference
    // Provide navigation
  }
}

// BlockReferenceIndicator
class BlockReferenceIndicator extends StatelessWidget {
  final String blockId;
  
  const BlockReferenceIndicator({required this.blockId});
  
  @override
  Widget build(BuildContext context) {
    // Show how many times this block is referenced
    // Provide quick navigation to references
  }
}
```

### 4. Editor Enhancements
- Add block reference autocomplete when typing `((`
- Visual indicators for referenced blocks
- Quick navigation to references
- Transclusion preview

## Estimated Time: 2 weeks

# STEP 11 — Markdown import/export becomes trivial

## What

- Serialize blocks to Markdown
- Parse Markdown into blocks

## Why

- Interoperability
- Longevity
- Trust

Block typing makes this deterministic.

# STEP 12 — Introduce semantic search (ADVANCED)

## What

- Generate embeddings per block
- Store vectors
- Semantic similarity search

## Why

PKM users expect discovery beyond keywords.

## Important constraint

- Semantic layer is **advisory**
- Never replaces explicit links

# STEP 13 — Add refactoring tools

## What

- Promote block → note
- Merge notes
- Split notes
- Move blocks between notes

## Why

Thinking evolves. Structure must follow.

# STEP 14 — Performance hardening

## What

- Virtualized lists
- Lazy loading blocks
- Indexed search
- Debounced persistence

## Why

PKM systems fail when they slow down.

# STEP 15 — Extensibility & plugins (optional)

## What

- Command hooks
- Plugin API
- User-defined views

## Why

Power users always want more.