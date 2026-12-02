# Nesting design (FR-3.28, FR-3.29)

Status: proposed on 2026-12-02. This document decides how blocks nest inside a note, before any code is written, as `docs/SYNC_DESIGN.md` did for sync. FR-3.28 (nested blocks) and FR-3.29 (folding) in `FUNCTIONNAL_SPECIFICATION.md` say what the user sees. This document says how it is stored, edited, exported and synced.

## 1. Goals and limits

- **Any text block can hold children.**
  - Note and folder blocks never become nested content.
  - Media blocks (image, PDF, file, bookmark) can be children but hold none.
- **Nothing written before nesting changes.** No migration rewrites a note, and a flat note stays a valid note.
- **Most of the code does not have to learn about nesting.**
  - About 40 queries find "the blocks of a note" or "the note of a block" through `block.parent_id`. They must keep working unchanged.
  - Only the code that cares about **document order** or **structure** changes. That code is listed in §6.
- **Sync stays convergent.** Concurrent indents, moves and deletes on two devices end in the same tree everywhere, with no lost block.

### Not in this design

- Nesting under a note's **title** block: the title stays the note's first top-level block and holds no children.
- Blocks shared between two parents: a block has one place, and references (FR-5.10) remain the way to show it elsewhere.
- Any depth limit in the data. The editor draws at most 8 levels of indent (FR-3.28); deeper blocks keep the indent of level 8.

## 2. Data model

### 2.1 One new column

`block` gets one nullable column, `parent_block_id TEXT`:

| Block | `parent_id` | `parent_block_id` |
|---|---|---|
| A folder, a note, a home-level image / PDF / file / bookmark | its folder, or NULL | NULL |
| A top-level block of a note | the note | NULL |
| A nested block | **the note**, still | the block it is nested under |

So `parent_id` keeps meaning "the note this block belongs to" for every content block, at any depth. `parent_block_id` is the structure **inside** the note.

### 2.2 Order

`order` stays a fractional position, but **among siblings**: the blocks with the same `parent_id` and the same `parent_block_id`.

- **Document order** is a depth-first walk:
  - the top-level blocks by `order`;
  - after each block, its children by `order`, recursively.
- **A move changes one row:** moving a block with 50 descendants updates only the block itself, never the descendants.

### 2.3 Invariants

1. **I1.** A block's `parent_block_id`, when set, names a live block **of the same note**: `parent_block.parent_id = block.parent_id`.
2. **I2.** No cycle: following `parent_block_id` always ends at a top-level block.
3. **I3.** The title is the top-level block with the smallest `order`.
   - It has no children: indenting the block right after the title (Tab) does nothing.
   - The title cannot be indented.
4. **I4.** A media block (`attachmentTypes`, `webbookmark`) is never a `parent_block_id`.

The editor keeps these invariants on every change. Sync can break I1 and I2 by merging, and §8.4 repairs them after each batch, deterministically.

### 2.4 Why not the alternatives

**A. `parent_id` is the real parent, plus a derived `note_id` column.**
- This is the textbook tree.
- But every one of the ~40 queries that joins a block to its note would move to `note_id`.
- And an older app on another device would see blocks whose parent is a block. Its editor loads `parent_id = note`, so they would vanish from its view.
- Rejected: too much change for no gain to the user.

**B. Recursive queries (`WITH RECURSIVE`) to find a block's note.**
- No new column.
- But every search, tag, backlink and task query would walk up the tree, which is slow on 50 000 notes (`docs/benchmarks/50k-notes.md`) and invasive.
- Rejected.

**C. `order` as a note-wide document position, with `parent_block_id` only for the structure.**
- Every "order by `order`" stays right.
- But moving a subtree rewrites the order of all its blocks, and a concurrent edit of one of them on another device tears the subtree apart. That needs a repair that guesses.
- Rejected in favour of sibling order (§2.2), whose moves touch one row.

### 2.5 Folding (FR-3.29)

- **The folded state** is the property `collapsed` (value `1`) on the block. Unfolding removes it.
  - It is an internal key (`BlockPropertyDatabase.internalKeys`), not shown in the property panel.
  - It syncs like every property, last change wins (sync design §4.4), as decided with the user.
- **A heading** folds its section through the same property. Its section is the blocks after it in document order up to the next heading of the same or a higher level, at its own depth.
- **Folding is display only:** search, tasks, export, links and references ignore it.

## 3. Schema version 15

The migration is additive:

```sql
ALTER TABLE block ADD COLUMN parent_block_id TEXT;
CREATE INDEX IF NOT EXISTS idx_block_parent_block ON block(parent_block_id);
```

- **No data is rewritten:** every existing block has `parent_block_id = NULL`, which means top level. That is what it is.
- **No foreign key on the new column**, like `block_references`. I1 is kept by the code, so a delete order inside a transaction never fails half-way.
- **Sync side tables** (only when sync is on, `sync_schema.dart`):
  - `block_clock` gets `parent_block_id TEXT`;
  - the trigger `sync_block_update` watches `parent_block_id` too, beside `parent_id`, `order` and `type`.

## 4. The editor

### 4.1 A flat list with depths

`RichTextEditor` keeps **one flat list** of `EditorBlock`s in document order, as today. Each `BlockNode` gains `parentBlockId`, and each `EditorBlock` a `depth` computed from it.

Why a flat list rather than a tree of widgets:
- The `ReorderableListView`, the caret moves between blocks, find and replace, the outline, undo and the remote rebase all work on that list today.
- A tree of widgets would rewrite all of them.
- With a flat list, they keep working on "the next block" and "the previous block". Only structural operations look at depths.

**Drawing.** The block row is indented by `depth × 30 px` (the list indent of `blocks/block.dart`), capped at 8 levels.
- A block with children shows a fold arrow in the gutter.
- A folded block hides its descendants from the visible list but keeps them in the model, with a "+3" count after its text.

### 4.2 Operations

| Action | Change |
|---|---|
| **Tab** | The block becomes the **last child** of the previous block at its own depth (its previous sibling), keeping its own children. With no previous sibling, nothing happens. Several selected blocks indent together, each under the same new parent. |
| **Shift+Tab** | The block becomes the **next sibling of its parent**. Its younger siblings stay with the old parent; Logseq differs here, but this keeps every other block where it was. |
| **Enter** in a block | The new block is a sibling right after it. If the block has visible children, the new block is its **first child** instead, which is where the caret visually is. |
| **Enter** on an empty nested block | Outdent (as Shift+Tab), as an empty list item ends a list. |
| **Backspace** on an empty block | Delete it. Its children take its place, same parent, in order, so nothing is lost. |
| **Backspace** at the start of a block | Merge into the previous block **in document order**. The merged block's children are appended to the children of the block it merged into. If that block is a media block, the merge is refused as today (FR-3.2). |
| **Move up / down** (Ctrl/Cmd+Shift+↑/↓, FR-3.19) | Swap with the previous / next **sibling**, subtree included. At the first or last sibling it moves out to the parent's level, like Logseq and Workflowy. |
| **Drag and drop** (FR-3.3) | The whole subtree moves; the row is dragged folded. The drop lands at the depth of the block above the drop point; the pointer's horizontal position chooses one level deeper, at most one deeper than the block above. |
| **Paste** of Markdown | Indented lists become nested blocks under the block pasted into, its depth plus the list's depth. |
| **Copy / Ctrl+A** (Markdown) | Indented as in the export (§7). |
| **Numbering** | A numbered item's number is its position in the run of numbered siblings. |

All of these are one undo step each (FR-3.6).

### 4.3 Save, undo and remote changes

- **Save.** `_persistNote` writes `parentBlockId` with each block.
  - The `_baseline` diff compares it too, so an indent alone is a change of one row.
  - `BlockOrders.normalize` runs **per sibling group** instead of on the whole list.
  - The note is still the `parent_id` of every block, as today.
- **Undo.** `BlockSnapshot` (`note_history.dart`) keeps `parentBlockId`. A restored snapshot rebuilds the depths.
- **Remote changes** (sync design §5.7). The rebase already merges blocks by id; `parentBlockId` is one more structure field. When the local and remote values differ and the local block was not moved in this session, the remote value wins. Then §8.4's repair rules run on the in-memory list.

### 4.4 Folding

- **Ctrl/Cmd+.** and the gutter arrow toggle `collapsed`.
- Anything that needs to show a hidden block **unfolds its ancestors first**, and the unfolding is saved:
  - find and replace (FR-3.23);
  - the outline (FR-4.13);
  - `scrollToBlock` (references, backlinks, search results);
  - `scrollToHeading` (FR-5.15).

## 5. What does not change

Every query that only needs "the note of a block" or "the blocks of a note" keeps `parent_id`:
- the tags of a note and the tag pages;
- links and backlinks;
- search results and their note;
- the semantic index;
- the graph;
- the tasks view's note grouping;
- reminders, pins, the daily note and templates' search exclusion.

Media blocks keep their place rules.

## 6. What changes outside the editor

| Area | Change |
|---|---|
| **Title** (I3) | Every "first block of the note" query adds `parent_block_id IS NULL`: `NoteTitles`, `SyncApplier._updateTitles`, the "not the title" `EXISTS (… e."order" < b."order")` checks of unlinked mentions (`link_database.dart`) and block search (`block_reference_database.dart`), `NoteVersions` (first block is the title), and `cephal_tree.dart`. Without it, a child with a low sibling order would be taken for the title. |
| **Document order** | Code that orders a note's blocks by `order` alone uses a depth-first walk instead, through one helper, `NoteTree.ordered(blocks)` in `models/`: the Markdown export, `NoteSections` (headings and their sections, FR-5.15 and FR-5.16), the version diff, the tasks of a note (FR-3.21), and the link preview. |
| **Refactoring** (FR-10.x) | A moved block takes its subtree: every descendant's `parent_id` becomes the new note, and the moved root's `parent_block_id` becomes NULL or the drop target. A selected block whose ancestor is selected too moves inside its ancestor. Promote to a note: the selected blocks' subtrees become the new note's blocks, the shallowest selected at top level. Split at a block: the split point is a top-level block; a split asked inside a subtree splits at its top-level ancestor. Merge: both trees are kept, the second after the first. |
| **Trash** (FR-2.13) | The payload already copies whole rows, so `parent_block_id` travels with it. Restoring a block whose parent block is gone puts it at top level. Text blocks still never go to the trash (they are merged or emptied). |
| **Versions** (FR-2.14) | `VersionBlock` gains `parent`. Old versions have none, so they are flat, which is what they were. A restore writes the old structure back, and the diff shows a block whose parent changed as "moved". |
| **References** (FR-5.11) | A transcluded block shows its children under it, read-only, folded beyond the first level. Editing a child opens the original note at it. |
| **Tasks** (FR-3.21) | A to-do whose parent block is a to-do is shown under it in the tasks view. Checking a parent never checks its children. |
| **Templates** (FR-6.7) | The copy keeps the structure: new ids, and the old-to-new id map applied to `parent_block_id`. |
| **Daily note, capture, import** | They create top-level blocks, so no change, except the Markdown import (§7). |

## 7. Markdown and `cephal.json`

### 7.1 Markdown export (FR-11.2), as decided with the user

- A child is written under its parent, indented by **four spaces** per level.
- A child of a list item (bullet, numbered, to-do) keeps its own marker.
- A child that is not a list item is written as an indented **list item** (`- text`), because Markdown has no other nesting. For example, a nested paragraph comes back as a bullet after a re-import. A nested heading keeps its `#` marks after the `- `.
- Code blocks and media under a parent are indented as list content (four spaces, no marker), which CommonMark reads as part of the list item.

### 7.2 Markdown import (FR-11.3) and paste

- An indented list item (two or more spaces, or a tab, deeper than the previous item) becomes a child of the previous item.
- Indentation is measured in the source's own unit: the smallest indent seen in that list.
- Indented content that is not a list item stays as today: a paragraph, or a code block when fenced.

### 7.3 `cephal.json` (FR-11.7)

- Each block of a note gets `"parentBlock": "<id>"` when nested.
- The blocks stay one flat list in document order, so an older reader still finds every block.
- `docs/FORMATS.md` is updated with the field and the export rules above.

## 8. Sync

### 8.1 One register for a place

- **One position register.** A block's place is `(parent_id, parent_block_id, order)`. It is one LWW register with the existing `position_stamp`: an indent, an outdent and a move are all a change of place, and the latest one wins as a whole.
- **Two registers was rejected.** Keeping `parent_block_id` in a register of its own could combine a move from one device with an indent from another into a place neither chose.

### 8.2 Recording

- **The trigger:** `sync_block_update` watches `parent_block_id` (§3).
- **The recorder:**
  - `SyncRecorder.flush` compares and stamps it with `parent_id` and `order`;
  - `block_clock.parent_block_id` keeps the last recorded value;
  - a dead block keeps it like the other registers.

### 8.3 Wire protocol 3

- **The wire:** `BlockChange` gains `parentBlockId`, written after `parentId`. The block encoding changes, so `SyncSession.protocol` becomes **3**.
- **Older devices:** an older device is refused with the existing protocol error, and the "Devices and sync" page says that the other device must be updated. Both devices have to run a version with nesting. A silently half-understood note would be worse: an old device would show the nested blocks as top-level ones, then save a move that flattens them for everyone.

### 8.4 Repairs after a batch

These are §5's rule family. They depend only on the merged state, so every device makes the same fix, written as a local change. They run after the cycle repair of folders:

1. **Parent block dead.** Device A deletes block P while device B nests a new block C under P.
   - C's parent becomes P's own parent block, read from P's dead `block_clock` row, walking up while that parent is dead too. At the top, C becomes a top-level block.
   - C never resurrects P: deleting P locally hands its children over (§4.2), so P's other children are already elsewhere.
2. **Parent block in another note (I1).** A moves P's subtree to note N2 while B adds C under P in N1.
   - C's note becomes **P's note**: `parent_id := P.parent_id`, applied from the top of each subtree down.
   - So a child follows its parent across notes, which is what both devices meant.
3. **Cycle (I2).** A puts X under Y, B puts Y under X: in each cycle, the block with the largest `position_stamp` becomes a top-level block of its note, as §5.4 does with folders at the root.
4. **Parent block missing** (never seen, an old peer, a bug): top level.
5. **Title with children** (I3). They move to top level right after the title, in their order.
6. **Media block as parent** (I4). Its children move to its own level, right after it.

### 8.5 Open editors

`SyncEvents.RemoteChanges` already reaches open editors, and §4.3 applies.

## 9. Performance

- Loading a note reads its blocks by `parent_id` as today, with one more column. The tree is built in Dart, which is linear in the note's size.
- The depth-first walk (`NoteTree.ordered`) is linear too, and only the code listed in §6 calls it.
- The index on `parent_block_id` serves the repairs of §8.4 and the subtree moves of refactoring.
- Nothing changes on the 50 000-note search and tag benchmarks.

## 10. Implementation steps

One PR each, in this order. Each step is usable and tested on its own:

1. **Model and storage:**
   - schema 15, `Block.parentBlockId`, `BlockNode.parentBlockId`, `NoteTree`;
   - the title and document-order fixes of §6;
   - `cephal.json`, versions, the trash, templates.

   No UI yet. Existing notes behave exactly as before, and the tests prove it.
2. **Editor:**
   - depths, drawing, Tab and Shift+Tab, Enter, Backspace, merge, move up and down;
   - save, undo, and the mobile Indent / Outdent actions.
3. **Folding:** `collapsed`, the arrow, Ctrl/Cmd+., heading sections, unfolding on find, links, outline and search.
4. **Drag and drop, refactoring, references, tasks view:** subtrees everywhere (§6).
5. **Markdown:** export, import and paste (§7), and `docs/FORMATS.md`.
6. **Sync:** registers, protocol 3, the repairs of §8.4, and convergence tests with nesting.

## 11. Tests

- **Model:**
  - `NoteTree.ordered` on random trees;
  - the invariants after each editor operation (a property test that applies random Tab, Shift+Tab, Enter, Backspace and moves to a note and checks I1 to I4 and that no block is lost);
  - the round trip through save and load.
- **Existing behaviour:** the whole current suite passes unchanged after step 1.
- **Editor widget tests:** for each row of §4.2, folding, and undo of each.
- **Export:** the Markdown export and import round trip of nested lists. A nested paragraph comes back as a list item, as decided. `cephal.json` round trips exactly.
- **Sync:**
  - one scenario per repair of §8.4 in `sync_applier_test.dart`;
  - `sync_convergence_test.dart` gains indent, outdent and subtree moves among its random changes;
  - a protocol 2 peer is refused with the update message.

## 12. Decisions

| Topic | Decision |
|---|---|
| Where nesting is stored | A new `parent_block_id` column; `parent_id` stays the note for every content block (§2.1) |
| Order | Among siblings; document order is a depth-first walk (§2.2) |
| Title | Never nested, never a parent (I3) |
| Editor | One flat list with depths (§4.1) |
| Tab and Shift+Tab | Tab nests under the previous sibling; Shift+Tab keeps the younger siblings with the old parent (§4.2) |
| Deleting a block | Its children take its place (FR-3.28) |
| Folded state | Property `collapsed`, synced (FR-3.29) |
| Markdown | Nested non-list blocks become indented list items (FR-3.28) |
| Sync | One place register for parent, parent block and order; protocol 3; deterministic repairs (§8) |
