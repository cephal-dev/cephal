# Nesting design (FR-3.28, FR-3.29)

Status: proposed on 2026-12-02, revised the same day. This document decides how blocks nest inside a note, before any code is written, as `docs/SYNC_DESIGN.md` did for sync. FR-3.28 (nested blocks) and FR-3.29 (folding) in `FUNCTIONNAL_SPECIFICATION.md` say what the user sees. This document says how it is stored, queried, edited, exported and synced.

**The choice, made with the user:** the tree is `block.parent_id` alone.
- A nested block's parent is the block above it.
- There is **no new column and no derived copy**.
- The note of a block is found by walking up the tree with recursive SQL.

The data model stays the one FR-2.3 describes: one parent per block.

## 1. Goals and limits

- **Any text block can hold children.**
  - Note and folder blocks never become nested content.
  - Media blocks (image, PDF, file, bookmark) can be children but hold none.
- **Nothing written before nesting changes.**
  - No migration and no schema change.
  - Every existing content block has its note as parent, which means top level.
- **Queries stay fast.** Every recursive query starts from a **small set**:
  - down from one note, to open it;
  - up from the blocks a search, a tag or a filter found, to know their notes.

  None walks the whole workspace on a user action (§3.3, §10).
- **Sync stays convergent.** Concurrent indents, moves and deletes on two devices end in the same tree everywhere, with no lost block.

### Not in this design

- Nesting under a note's **title**: the title stays the note's first child and holds no children.
- Blocks shared between two parents: a block has one place, and references (FR-5.10) show it elsewhere.
- Any depth limit in the data. The editor draws at most 8 levels of indent (FR-3.28); deeper blocks keep the indent of level 8.

## 2. Data model

### 2.1 `parent_id` is the real parent

| Block | `parent_id` |
|---|---|
| A folder, a note, a home-level image / PDF / file / bookmark | its folder, or NULL at the root (unchanged) |
| A top-level block of a note | the note (unchanged) |
| A nested block | **the block it is nested under** |

`order` stays a fractional position **among siblings**, the blocks with the same `parent_id`, as it is today. Document order is a depth-first walk:
- the note's children by `order`;
- after each block, its children by `order`, recursively.

Moving a block with 50 descendants changes one row: the block's own `parent_id` and `order`.

The schema stays at version 14. The existing index on `block(parent_id)` serves both directions of the walk.

### 2.2 Invariants

1. **I1.** Walking up from a content block reaches a **note** before any folder or the root. The parent chain of a content block is content blocks, then one note.
2. **I2.** No cycle.
3. **I3.** The **title** is the note's direct child with the smallest `order`.
   - It holds no children: Tab on the block after the title does nothing.
   - The title cannot be indented.
4. **I4.** A media block (`attachmentTypes`, `webbookmark`) is never a parent, except, since 2026-12-19, a **recording** (`audio`) or a **link** (`webbookmark`) inside a note, which holds the text that comes from it: its transcript, its page (`docs/DERIVED_TEXT_DESIGN.md`, sync protocol 6), and, since 2026-12-22, an **image**, which holds the text read in it (data level 8).

The editor keeps these invariants on every change. Sync can break I1 and I2 by merging, and §8.3 repairs them after each batch, deterministically.

### 2.3 Folding (FR-3.29)

- **The folded state** is the property `collapsed` (value `1`) on the block. Unfolding removes it.
  - It is an internal key (`BlockPropertyDatabase.internalKeys`), not shown in the property panel.
  - It syncs like every property, last change wins (sync design §4.4).
- **A heading** folds its section through the same property. Its section is the blocks after it in document order up to the next heading of the same or a higher level, at its own depth.
- **Folding is display only:** search, tasks, export, links and references ignore it.

## 3. Finding the note of a block

### 3.1 Two shared CTEs

All the queries that need the tree go through **two named CTE fragments** in one file, `lib/services/database/note_tree_sql.dart`. This works like `TemplateService.templateTreeSql`, used today as `WITH RECURSIVE $templateTreeSql SELECT …`.

**Down: the blocks of a note** (`noteBlocksSql`), to open, export, version or index a note:

```sql
note_blocks(id, depth) AS (
  SELECT id, 1 FROM block WHERE parent_id = :note
  UNION ALL
  SELECT b.id, nb.depth + 1 FROM block b
  JOIN note_blocks nb ON b.parent_id = nb.id
  WHERE nb.depth < 64
)
```

**Up: the note of some blocks** (`blockNotesSql`), for search results, tags, backlinks, tasks and references. It walks up from a starting set until it meets a note:

```sql
block_notes(block_id, at, depth) AS (
  SELECT s.id, b.parent_id, 1 FROM <start set> s JOIN block b ON b.id = s.id
  UNION ALL
  SELECT bn.block_id, p.parent_id, bn.depth + 1 FROM block_notes bn
  JOIN block p ON p.id = bn.at
  WHERE p.type <> 'note' AND bn.depth < 64
)
-- note of each block: the row whose `at` is a note
SELECT bn.block_id, bn.at AS note_id FROM block_notes bn
JOIN block n ON n.id = bn.at AND n.type = 'note'
```

- **The starting set** is the query's own: the FTS matches, the blocks of a tag, the to-do items, the sources of links to a note.
- **The depth guard** (`< 64`) stops the walk if a cycle exists for a moment during a merge (§8.3). It is far above any real nesting.
- **A top-level block** (today, every block) stops after one step, so a workspace without nesting pays one extra join per query.

### 3.2 Which queries change

**They do not change** when they only deal with notes and folders, or only with a note's **direct** children:
- the home list, folders, pins, the daily note, templates as notes, aliases and property search (properties are on notes);
- the trash and the attachment subtrees, already recursive (`trash_service.dart`, `attachment_store.dart`, `block_database.dart`);
- **titles**: `NoteTitles` and `SyncApplier._updateTitles` read the note's first direct child, which is the title by I3.

**They change to `blockNotesSql`**, because they ask "which note is this block in":

| Where | Today |
|---|---|
| Search results and their note (`block_content_database.dart`) | `CASE … ELSE b.parent_id END` |
| Tags of a note, tag pages, tag-filtered home (`tag_database.dart`) | `b.parent_id AS note_id`, `JOIN block nb ON nb.id = b.parent_id` |
| Backlinks, unlinked mentions (`link_database.dart`) | `JOIN block nb ON nb.id = sb.parent_id AND nb.type = 'note'` |
| Block search and references (`block_reference_database.dart`) | `b.parent_id AS note_id` |
| Tasks view and reminders (`task_service.dart`, `task_reminders.dart`) | `JOIN block nb ON nb.id = b.parent_id AND nb.type = 'note'` |
| Semantic index (`semantic_index.dart`) | `b.parent_id AS note_id`, `n.type = 'note'` |
| Graph (`graph_service.dart`) | the links' source note through `parent_id` |
| Note switcher, link preview, refactoring sources | the note of a block |

**They change to `noteBlocksSql`**, because they ask "every block of this note":
- loading a note (`BlockDatabase.getBlocksByNoteId`);
- the workspace snapshot of the export;
- `NoteSections`;
- the editor's link refresh (`editor.dart`);
- the version snapshot (`NoteVersions`);
- templates' copy;
- the sync fixes that rebuild a note's derived rows.

**The "not the title" checks** of unlinked mentions and block search are `NOT EXISTS (… e."order" < b."order")` among siblings today. They become "the block is not its note's title": the block's parent is a note **and** it has no earlier sibling. Otherwise, the first child of any nested list would be taken for a title.

### 3.3 Rules for every query

- **Start from the smallest set the query has**, never from all blocks.
- When a whole-workspace pass is needed (the semantic index's first build, the backup), go note by note down with `noteBlocksSql`, in batches, in the background, as the index already does.
- `IN (…)` over a starting set stays cut in chunks of `BlockContentDatabase.maxParameters`, or goes through a temporary table as the graph does (`CLAUDE.md`).

## 4. The editor

### 4.1 A flat list with depths

`RichTextEditor` keeps **one flat list** of `EditorBlock`s in document order, as today. Each `EditorBlock` gains a `depth`, computed when the note is loaded from the tree `noteBlocksSql` returns. Each `BlockNode` keeps its real `parentId`.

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
| **Shift+Tab** | The block becomes the **next sibling of its parent**. Its younger siblings stay with the old parent, so every other block stays where it was. |
| **Enter** in a block | The new block is a sibling right after it. If the block has visible children, the new block is its **first child** instead, which is where the caret visually is. |
| **Enter** on an empty nested block | Outdent (as Shift+Tab), as an empty list item ends a list. |
| **Backspace** on an empty block | Delete it. Its children take its place, same parent, in order, so nothing is lost. |
| **Backspace** at the start of a block | Merge into the previous block **in document order**. The merged block's children are appended to the children of the block it merged into. If that block is a media block, the merge is refused as today (FR-3.2). |
| **Move up / down** (Ctrl/Cmd+Shift+↑/↓, FR-3.19) | Swap with the previous / next **sibling**, subtree included. At the first or last sibling it moves out to the parent's level. |
| **Drag and drop** (FR-3.3) | The whole subtree moves; the row is dragged folded. The drop lands at the depth of the block above the drop point; the pointer's horizontal position chooses one level deeper, at most one deeper than the block above. |
| **Paste** of Markdown | Indented lists become nested blocks under the block pasted into. |
| **Copy / Ctrl+A** (Markdown) | Indented as in the export (§7). |
| **Numbering** | A numbered item's number is its position in the run of numbered siblings. |

All of these are one undo step each (FR-3.6).

### 4.3 Save, undo and remote changes

- **Save.**
  - `_persistNote` writes each block's real `parentId` instead of forcing the note, as `editor.dart` does today with `toBlock(parentId: widget.node.id)`.
  - The `_baseline` diff compares `parentId` too, so an indent alone is a change of one row.
  - `BlockOrders.normalize` runs **per sibling group** instead of on the whole list.
  - Deleted blocks are found among the note's whole subtree, not only its direct children.
- **Undo.** `BlockSnapshot` (`note_history.dart`) keeps `parentId`. A restored snapshot rebuilds the depths.
- **Remote changes** (sync design §5.7). The rebase already merges blocks by id, and the parent is one more structure field. When the local and remote parents differ and the local block was not moved in this session, the remote one wins. Then §8.3's repairs run on the in-memory list.

### 4.4 Folding

- **Ctrl/Cmd+.** and the gutter arrow toggle `collapsed`.
- Anything that needs to show a hidden block **unfolds its ancestors first**, and the unfolding is saved:
  - find and replace (FR-3.23);
  - the outline (FR-4.13);
  - `scrollToBlock` (references, backlinks, search results);
  - `scrollToHeading` (FR-5.15).

## 5. Document order

One Dart helper, `NoteTree` (`lib/models/note_tree.dart`), builds the tree of a note from its rows and gives:
- the depth-first order;
- each block's depth;
- its ancestors;
- its subtree.

Everything that used "the note's blocks by `order`" uses it:
- the editor's load;
- the Markdown export and Ctrl+A copy;
- `NoteSections` (a heading's section, FR-5.15 and FR-5.16);
- the version diff;
- the tasks of a note in the tasks view;
- the link preview card.

## 6. Other features

| Area | Change |
|---|---|
| **Refactoring** (FR-10.x) | A moved block takes its subtree: only the moved root changes parent (to the target note, or a block in it). A selected block whose ancestor is selected too moves inside its ancestor. Promote to a note: the selected blocks' subtrees become the new note's blocks, the shallowest selected at top level. Split at a block: the split point is a top-level block; a split asked inside a subtree splits at its top-level ancestor. Merge: both trees are kept, the second after the first. |
| **Trash** (FR-2.13) | Unchanged: the subtree query already follows `parent_id` down, and the payload copies whole rows. Restoring a block whose parent block is gone puts it at the top level of its note. Text blocks still never go to the trash (they are merged or emptied). |
| **Versions** (FR-2.14) | `VersionBlock` gains `parent`. Old versions have none, so they are flat, which is what they were. A restore writes the old structure back, and the diff shows a block whose parent changed as "moved". |
| **References** (FR-5.11) | A transcluded block shows its children under it, read-only, folded beyond the first level. Editing a child opens the original note at it. |
| **Tasks** (FR-3.21) | A to-do whose parent is a to-do is shown under it. Checking a parent never checks its children. |
| **Templates** (FR-6.7) | The copy keeps the structure: new ids, with the old-to-new id map applied to `parent_id`. |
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

### 7.3 `cephal.json` (FR-11.7): no format change

`cephal.json` is already a tree: every block has `"children"`. A nested block simply appears in its parent's `children`, and `restoreInto` already writes `parent_id` from the nesting. `docs/FORMATS.md` gets a sentence saying that content blocks can now have children, and gets the Markdown rules above.

## 8. Sync

### 8.1 Nothing new to record

- **The parent is already synced.** A block's place, `(parent_id, order)`, is already one LWW register with `position_stamp` (sync design §4.2), recorded by the triggers and the recorder, and sent on the wire.
- **No change** to `block_clock`, the triggers, `SyncChanges` or the wire encoding.

### 8.2 Protocol 3 anyway

- **Why.** An older device would accept a block whose parent is a block, but its editor loads only a note's direct children. It would show the note without its nested blocks, and its tag, task and backlink queries would miss them.
- **So** `SyncSession.protocol` becomes **3**. An older device is refused with the existing protocol error, and the "Devices and sync" page says that the other device must be updated.

### 8.3 Repairs after a batch

> **As built (2026-12-03), `SyncApplier._repairNesting`:**
> - **Rule 1 (dead parent):** not built as written. The existing §5.2 rule already keeps a block alive when a child was added under it elsewhere, so nothing is lost, but the parent comes back instead of the child moving up.
> - **Rules 2 and 3 (cycle, or a chain that reaches a folder):** the block moved last gets the missing parent `SyncApplier.cycleParent`. `repairOrphans` then puts it into a recovered note with a fixed id after the session, the same on every device.
> - **Rules 5 and 6:** built as written.

These are §5's rule family. They depend only on the merged state, so every device makes the same fix, written as a local change. They run after the existing folder cycle repair:

1. **Parent block dead.** Device A deletes block P while device B nests a new block C under P.
   - C's parent becomes P's own parent, read from P's dead `block_clock` row (it keeps its registers), walking up while that parent is dead too, up to the note.
   - C never resurrects P: deleting P locally hands its children over (§4.2), so P's other children are already elsewhere.
   - Moving across notes is the same rule: a child whose parent moved to another note **simply follows it**, since its parent pointer did not change. This is the main gain of the parent-only model in sync.
2. **Cycle (I2).** A puts X under Y, B puts Y under X.
   - The walk up meets the cycle instead of a note.
   - In each cycle, the block with the largest `position_stamp` moves to the top level of **the note of the cycle's other parent chain**, when one of the cycle's blocks had a parent outside the cycle before the batch. Both devices see that pre-batch parent in the dead or live `block_clock` row they merged.
   - Otherwise, it moves into a recovered note in the Inbox, with a fixed id from the block id, as `repairOrphans` does (sync design §5.3).
   - This needs two concurrent Tabs of two blocks under each other before a sync, so it is rare.
3. **Reaches a folder or the root (I1).** Possible only through a bug or an old peer. The block moves to the top level of a recovered note, as in rule 2.
4. **Parent missing** (never seen): the existing `repairOrphans`, which already handles "the blocks of a missing note". It is extended to a missing parent block: walk up the dead rows as in rule 1, else a recovered note.
5. **Title with children** (I3). They move to top level right after the title, in their order.
6. **Media block as parent** (I4). Its children move to its own level, right after it. A recording, a link (since protocol 6) or an image (since data level 8) inside a note keeps them; a link of the home screen does not. Since protocol 7 this repair, like the ones of tables, is skipped while a newer version of the app was heard of: what a type may hold is the newest version's to say (`docs/SYNC_DESIGN.md` §7.7).

The existing folder cycle search (`_breakCycles`, notes and folders only) gets a sibling for content blocks, limited to the blocks moved in the batch.

### 8.4 Open editors

`SyncEvents.RemoteChanges` already reaches open editors, and §4.3 applies.

## 9. Performance

- **Opening a note** walks down from it: one indexed step per level, over a few hundred rows. A flat note needs one step plus one empty one.
- **Search, tags, backlinks and tasks** walk up from their own matches: one indexed step per level of each match, typically one.
- **The semantic index and the backup** walk down note by note, in the background, as today.
- **The cost for a workspace with no nesting** is one extra join per query.

The numbers are checked by a benchmark before the editor work starts (§10, step 1), on the 50 000-note set (`CEPHAL_BENCH_DIR`) with a share of nested blocks:

| Query | Target |
|---|---|
| Open a note of 300 blocks, 4 levels | < 10 ms |
| Full-text search, 50 results with their notes | < 30 ms |
| A tag page | < 30 ms |
| The tasks view (all open to-dos) | < 100 ms |
| A note's backlinks | < 20 ms |

If a target is missed, the fallback keeps the `block` table as it is: a derived, unsynced **cache table** `block_note(block_id, note_id)`, rebuilt from the tree and written in the same transactions. It would be decided then, not now.

**Measured on 2026-12-02** (`docs/benchmarks/nesting.md`, 1 000 000 blocks, 36 % nested). The fallback is **not needed**:
- opening a note, search, tag pages and the tag filter are as fast as before nesting or faster;
- backlinks take 2 to 3 ms more;
- the tasks view is 15 to 49 % slower on a set with 50 000 open to-dos.

The common-word search and the tasks view miss their targets as they already did before nesting, which is performance work of its own (FR-15.x).

Three rules came out of it, kept in `note_tree_sql.dart`:
1. read a walk with `CROSS JOIN` from the walk's side;
2. carry the parent's type in the upward walk instead of joining notes;
3. never read a CTE both in a ranking and in a recursive walk (use a temporary table).

## 10. Implementation steps

One PR each, in this order. Each step is usable and tested on its own:

1. **Model, queries and benchmark:**
   - `note_tree_sql.dart`, `NoteTree`;
   - the queries of §3.2;
   - the editor's load and save writing real parents;
   - versions, templates;
   - the benchmark of §9.

   No UI change yet. Existing notes behave exactly as before, and the whole current suite proves it.
2. **Editor:**
   - depths, drawing, Tab and Shift+Tab, Enter, Backspace, merge, move up and down;
   - undo, and the mobile Indent / Outdent actions.
3. **Folding:** `collapsed`, the arrow, Ctrl/Cmd+., heading sections, unfolding on find, links, outline and search.
4. **Drag and drop, refactoring, references, tasks view:** subtrees everywhere (§6).
5. **Markdown:** export, import and paste (§7), and `docs/FORMATS.md`.
6. **Sync:** protocol 3, the repairs of §8.3, and convergence tests with nesting.

## 11. Tests

- **Model:**
  - `NoteTree` on random trees;
  - the invariants after each editor operation (a property test that applies random Tab, Shift+Tab, Enter, Backspace and moves to a note, then checks I1 to I4 and that no block is lost);
  - the round trip through save and load.
- **Queries:** each query of §3.2 on a note with nested blocks finds the right note (a tag three levels down counts for its note, a link from a nested block is a backlink, a nested to-do is in the tasks view).
- **Existing behaviour:** the whole current suite passes unchanged after step 1.
- **Editor widget tests:** for each row of §4.2, folding, and undo of each.
- **Export:** the Markdown export and import round trip of nested lists. A nested paragraph comes back as a list item, as decided. `cephal.json` round trips exactly.
- **Sync:**
  - one scenario per repair of §8.3 in `sync_applier_test.dart`;
  - `sync_convergence_test.dart` gains indent, outdent and subtree moves among its random changes;
  - a protocol 2 peer is refused with the update message.
- **Benchmark:** the table of §9, tagged `benchmark`.

## 12. Decisions

| Topic | Decision |
|---|---|
| Where nesting is stored | `parent_id` only, the real parent; no new column, no derived copy (decided with the user) |
| Finding a block's note | Recursive SQL walking up from the query's own matches, through two shared CTEs (§3) |
| Order | Among siblings; document order is a depth-first walk (§2.1, §5) |
| Title | The note's first direct child; never nested, never a parent (I3) |
| Editor | One flat list with depths (§4.1) |
| Tab and Shift+Tab | Tab nests under the previous sibling; Shift+Tab keeps the younger siblings with the old parent (§4.2) |
| Deleting a block | Its children take its place (FR-3.28) |
| Folded state | Property `collapsed`, synced (FR-3.29) |
| Markdown | Nested non-list blocks become indented list items (FR-3.28); `cephal.json` unchanged |
| Sync | The existing place register; protocol 3; deterministic repairs (§8) |
| Performance | Checked by a benchmark before the editor work; a derived cache table only if it fails (§9) |
