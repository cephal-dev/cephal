# Block-Based PKM App – Functional Specification

## 1. Core Principles

- Block-first architecture (blocks are atomic units of thought)
- Local-first, offline-first
- Link-driven knowledge (links > folders)
- Fast, keyboard-centric UX
- Long-term data ownership & transparency
- Emergence over rigid structure

---

## 2. Data Model (Conceptual)

### Blocks
- Every paragraph / list item / heading is a block
- Each block has:
  - Stable unique ID
  - Text content
  - Parent note/page
  - Position/order
  - Metadata (created, updated)

### Notes / Pages
- A note is a container of blocks
- Notes can be created from blocks
- Notes have:
  - Title (optional)
  - Blocks
  - Metadata

---

## 3. Linking & Navigation

### Bi-Directional Linking
- Wiki-style links (`[[Note]]`)
- Block-level links (`((block-id))`)
- Automatic backlinks
- Backlinks displayed with surrounding context

### Block References & Transclusion
- Embed blocks inside other notes
- Edits propagate everywhere
- Visual indicator for referenced blocks

### Navigation
- Backlinks panel
- Linked mentions (implicit references)
- Breadcrumbs / light hierarchy where applicable

---

## 4. Search & Discovery

### Keyword Search
- Full-text search across blocks
- Fuzzy matching
- Relevance ranking
- Filters:
  - Tags
  - Date
  - Note type
  - Source

### Semantic Search (Meaning-Based)
- Semantic similarity across blocks and notes
- “Notes related to this one”
- Semantic suggestions while searching or writing
- User control:
  - Toggle on/off
  - Explain why results are suggested

---

## 5. Tags & Metadata

### Tags
- Inline tags (`#concept`)
- Tag autocomplete
- Tag pages
- Optional nested tags (`#topic/subtopic`)

### Block Metadata
- Creation date
- Last modified
- Source reference
- Optional custom properties

---

## 6. Writing & Capture Workflow

### Capture
- Instant note creation
- Low-friction writing
- Quick capture inbox
- Keyboard-first interactions

### Note Types (Convention-Based)
- Fleeting notes
- Literature notes
- Permanent notes
- Project notes
- Templates supported (not enforced)

---

## 7. Editing & Refactoring

- Split block → new note
- Merge notes
- Promote block → note
- Drag & drop blocks across notes
- Reorder blocks freely
- Refactor without breaking links

---

## 8. Views & Visualization

### Graph Views
- Local graph (current note + neighbors)
- Global graph (optional)
- Filters by:
  - Tags
  - Link types
  - Time range
- Graph used as navigation, not decoration

### Alternative Views
- Linked notes list
- Tag-based views
- Search-driven exploration

---

## 9. Media & Content Support

- Markdown-first
- Code blocks
- Math (LaTeX)
- Images
- PDF attachments (annotation-friendly preferred)
- Text remains primary medium

---

## 10. Intelligence & Assistance (Optional, Explainable)

- Related note suggestions
- Link suggestions while typing
- Topic clustering
- Never opaque:
  - Explain recommendations
  - Allow disabling features
  - No forced automation

---

## 11. Performance & Scale

- Instant search
- Handles 50k+ notes without degradation
- No UI lag during typing or navigation

---

## 12. Storage, Sync & Ownership

### Storage
- Local storage (SQLite + files acceptable)
- Transparent data model
- Easy export (Markdown, JSON, etc.)

### Sync
- Optional
- Conflict-safe
- Never blocks local usage

### Ownership
- No vendor lock-in
- Notes survive long-term (10+ years)
- User fully owns data

---

## 13. Extensibility

- Plugin system or scripting
- Custom commands
- User-defined views
- Public API or local access

---

## 14. Explicit Non-Goals

- Rigid schemas
- Mandatory folders
- Intrusive AI
- Cloud-only operation
- Heavy animations over performance

---

## 15. Success Criteria

- Writing feels frictionless
- Knowledge emerges through links
- Refactoring is painless
- Search always finds “what I meant”
- User trusts the system long-term

