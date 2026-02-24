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

# STEP 8 — Introduce a Note repository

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

# STEP 9 — Add a parsing & indexing layer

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

# STEP 10 — Implement backlinks & block references

## What

- Backlinks computed from indexes
- Block references resolved at render time

## Why

This is core PKM functionality.

## Outcome

- Click a block → see where it’s referenced
- Embed blocks inside other notes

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