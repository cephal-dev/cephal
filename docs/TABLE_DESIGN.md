# Table design (FR-3.24)

Status: accepted on 2026-12-16, replaces the first draft of PR #217 (one block holding the Markdown table).

## 1. Why blocks

The first draft stored a table as the Markdown text of one block, merged by sync as text (FR-12.6). A simulation of two devices editing the same table, then merging with the text CRDT, gave:

| Device A | Device B | Merged |
|---|---|---|
| edits a cell | edits another cell of the row | correct |
| adds a row | adds a row | correct |
| moves the row "tea" | changes a cell of that row | **the edit lands in another row** |
| moves a column | changes a cell | **the edit lands in another column** |
| deletes a column | changes a cell of it | **the edit lands in the next column** |
| deletes a row | changes a cell of it | **the edit lands at the start of the next row** |

A text CRDT sees a move or a delete of a row or column as text removed and written again. A concurrent edit hangs on the characters around it, so it ends up in the wrong cell, with no conflict shown. That is silent data corruption, against the first goal of sync.

So a table is a tree of blocks, and each kind of change is a change sync already merges safely: a row's place is a position register, a cell's text is the text CRDT of that cell alone, a column's place and settings are registers of its own block.

### 1.1 Goals

- Concurrent edits of different cells, rows and columns all survive, in the right cell (§8.2).
- The editor reads and writes a table through one model (`TableGrid`), so the next steps (column types, sorting, filters, formulas: tables as databases, kept in mind in FR-3.24) add to the column blocks without a new storage.
- Cells are ordinary text blocks: links, tags, references, search, find and replace, spell check, undo and the version history work in them as in a paragraph, with no code of their own.

### 1.2 Not in this design

- A cell holding several blocks (a list, an image). A cell is one line of text.
- Column types, sorting, filters, formulas, a cell as a link to a note (databases). §9 says where they will go.
- Merged cells.

## 2. Data model

### 2.1 Four block types

```
note
└── table                     content: empty
    ├── tableColumn           content: the column's settings (JSON, §2.3)
    ├── tableColumn
    ├── tableRow              content: empty; the first row is the header
    │   ├── tableCell         content: the cell's text
    │   └── tableCell
    └── tableRow
        ├── tableCell
        └── tableCell
```

- A **table** is a content block like a paragraph: at the top level of a note or nested under a block (FR-3.28). It moves, folds, goes to the trash, to another note (FR-10.1) with its whole subtree.
- Its **columns** and **rows** are its children. Columns come in their `order`, rows in theirs; they are siblings, but nothing depends on how the two orders compare. The editor puts the columns first.
- The **header** is the first row. It is a row like the others, so a header cell is a cell: same text, same indexing. Nothing moves above it: the editor never inserts or moves a row before the first one.
- A **cell** is a child of its row.

### 2.2 A cell's column is in its id

A cell must know its column, and the column must survive moves of both. The cell's id is derived from its row and its column:

```
cellId = IdFactory.named('table-cell:<row id>:<column id>')   // UUID v5
```

- Moving a column changes nothing in the cells. Moving a row moves its cells with it, as children.
- The view finds the cell of `(row, column)` by computing its id. There is no property to read and nothing to keep in step.
- Two devices that create the same cell (a row added on one, a column on the other, then both type in the new cell) make the **same block**, and its text merges as one CRDT (as daily notes do, sync design §5.6).
- A cell whose id is not that of a live `(row, column)` pair is an **orphan**: never shown, never exported, deleted by the sync repairs (§8.3).
- Code that copies blocks with new ids (templates FR-6.7, a version restored over moved blocks FR-2.14) computes the new cell ids from the new row and column ids: `TableTree.remapIds`.

### 2.3 Column settings

A column block's content is a JSON object, empty when everything is the default: `{"align":"center"}`. It is a plain value for sync (`ContentKind.value`, like a folder's name): the last change wins, which is right for a setting. Later keys go in the same object: `type`, `format`, a formula (§9).

The header's text is not in the column block: it is the header cell's, so it merges as text and is indexed as text.

### 2.4 Invariants

- **T1.** A `tableColumn` or `tableRow` has a `table` as parent; a `tableCell` has a `tableRow`.
- **T2.** A table holds only columns and rows; a row only cells; a cell, a column holds nothing.
- **T3.** A table has at least one column and one row (the header).
- **T4.** A cell's id is `cellId(row, column)` of its row and of a live column of its table (else an orphan, §8.3).
- **T5.** A missing cell reads as empty.

The editor keeps T1 to T5; the sync repairs (§8.3) restore T1, T2 and T4 after a merge. T3 is the editor's: a table cannot lose its last row or column there; after a merge that leaves a table with none, the view shows "empty table" with its "+" buttons.

## 3. The model in Dart

- `TableModel` (`lib/models/table_model.dart`) stays the **Markdown codec**: parsing (`parse`, `startsTable`, `isRow`), writing (`toMarkdown`), cells as strings and alignments. Export, import and paste go through it.
- `TableGrid` (`lib/models/table_tree.dart`): a table read from its blocks. Columns (id, settings), rows (ids), and `cell(row, column)`; built from any list of `BlockNode`s holding the subtree (`TableGrid.of(table, blocks)`), so the editor, the exporter and the tests share it. `toModel()` gives the `TableModel` of its text.
- `TableTree`: `cellId`, `nodesFor(model, parentId, order)` (the blocks of a new table, in document order: the table, its columns, then each row followed by its cells), `remapIds`.
- `ColumnSettings`: the JSON of §2.3.

## 4. The editor

### 4.1 Cells are editor blocks, drawn by the table

`RichTextEditor` keeps its one flat list of `EditorBlock`s in document order (nesting design §4.1). The parts of a table (columns, rows, cells) are in that list, right after their table, like the children of a folded block, and are **hidden** from the list's rows (`_hidden`). The table's row draws them: `TableBlockView` asks the editor for the table's `TableGrid` of `EditorBlock`s and builds one text field per cell on that cell's own controller and focus node.

What follows from it:

- **Saving** (`_persistNote`), the `_baseline` diff, **undo** (`NoteHistory` snapshots), the **remote rebase** (sync design §5.7) and the version history see every part as a block. They need no table code.
- **Find and replace**, **spell check**, the `[[`, `((` and `#` **suggestions**, **link styling** and the **inline-style shortcuts** work in a cell because it is an `EditorBlock`. The suggestions anchor to the cell: its field is wrapped in the cell's `CompositedTransformTarget`.
- **Indexing** (links, tags, references, backlinks, the graph) is per block: a tag in a cell is the cell's.

### 4.2 What a cell does not do

A cell is a field of a grid, not a paragraph. The editor checks `EditorBlock.isTablePart` at these points:

- **Keys.** A cell's `onTableKey` (set by the table view) gets every key first: Tab, Shift+Tab, Enter, the arrows, Escape, Backspace and Delete at the edges. So none of the editor's block keys (new block, merge, indent, Backspace on an empty block) reach a cell. Ctrl/Cmd+Z / Y and the inline styles go on to the editor; Ctrl/Cmd+Shift or Alt+Shift with an arrow move **the table**.
- **Text input.** The cell's field has no Markdown shortcut (`# `, `- `, `> `, three backticks), no `/` menu, no paste of Markdown blocks, and a URL does not make it a bookmark. A line break typed on a phone's keyboard is Enter (the cell below); a pasted one becomes a space.
- **Guards** in the editor's block operations: remove, merge, Enter, indent / outdent, drop and "after this block" insertions (`_lastFocusedOrLast`, media, voice) never act on a part; they act on the table, or not at all.
- A block after a table never merges into it (`_isPrecededByProtectedBlock`).
- Removing a table removes its whole subtree, never hands its parts to its parent.

### 4.3 Operations

Each is one undo step. The editor changes the list, then `_structureChanged` gives orders and depths as for any move.

| Action | Blocks |
|---|---|
| "Table" in the `/` menu | a table, 3 columns, a header row and 2 rows, 9 cells, after the block (or in place of an empty paragraph), and a paragraph after it at the end of the note |
| Insert row above / below, Tab in the last cell, Enter in the last row | a row at that place, a cell per column |
| Delete row | the row and its cells (never the header, never the last row) |
| Move row up / down | the row's place among the rows (never above the header) |
| Insert column left / right, "+" | a column at that place, a cell in each row |
| Delete column | the column and its cell in each row (never the last column) |
| Move column left / right | the column's place among the columns |
| Align | the column's settings |
| Delete table | the table's subtree |

A cell missing from a row (T5) is **made** when the editor opens the note or takes in a remote change (`_ensureTableCells`), with its derived id: it is written at the next save. Two devices that both make it make the same block.

### 4.4 Drawing

As in the first draft: a Flutter `Table` in a sideways scroll, the header on `surfaceContainerHighest`, borders in `outlineVariant`, column widths from the widest cell between 96 and 280 px, the column's alignment. The cell's context menu (right click, long press on phones) holds the row, column and table actions; "+" buttons add a row and a column.

## 5. Document order and the rest of the app

- **Search** (FR-7.x): a cell is a text block in `block_content_fts`; a search result opens the note on that cell. A table, a column (its JSON) and a row index nothing (`_ftsContent`).
- **Queries** (FR-8.6): `is:block` lists matching cells like any block. Columns' settings are not text.
- **Semantic search** (FR-7.8): cells are not embedded in this step (too short to mean much alone). A later step can embed a row as one passage.
- **Word counts** (FR-3.27): the cells' words.
- **Outline** (FR-4.13), **tasks** (FR-3.20): nothing to do.
- **Transclusion** (FR-5.11): `((cell id))` shows that cell's text, like any block.
- **Templates** (FR-6.7) and **version restore** (FR-2.14): copied with `TableTree.remapIds` (§2.2).
- **Trash, refactoring, drag and drop**: a table moves and goes with its subtree, as any nested block.

## 6. Markdown and `cephal.json`

- **Export** (FR-11.2), copy as Markdown, Markdown files of the backup: `MarkdownExporter` writes a table from its `TableGrid` as a GitHub table (`TableModel.toMarkdown`, cells not padded), and skips its parts.
- **Import** (FR-11.3) and **paste**: `MarkdownParser` still reads a table as one `ParsedBlock(table, markdown)`. Whoever makes blocks from it (`MarkdownImporter`, `_pasteMarkdown`) calls `TableTree.nodesFor`.
- **`cephal.json`** (FR-11.7): no change of format: the table is a block with `children` (columns and rows, rows with cells), a column's `content` its settings. Restore reads the tree as it reads any.

## 7. Sync: new block types

- `table`, `tableRow` and `tableColumn` are value blocks (`valueTypes`): no text CRDT, their content is empty or a setting. `tableCell` is a text block.
- `SyncSession.protocol` goes from 4 to **5**: an older device would show the parts as paragraphs under paragraphs. It is refused with the existing protocol error.

## 8. Merges

### 8.1 Nothing new to record

A row's or a column's place is its position register; a cell's text is its CRDT; settings are a value. The triggers and the recorder already record them.

### 8.2 Concurrent edits

| Device A | Device B | After the merge |
|---|---|---|
| edits a cell | edits another cell (any row, any column) | both edits |
| edits a cell | edits the same cell | the text CRDT merges both |
| moves a row / column | edits a cell of it | the moved row / column holds the edit |
| moves a column | moves another column | both moves (positions are per column) |
| adds a row | adds a column | the new row's cell in the new column is made empty by the first editor that opens the note (§4.3) |
| deletes a row | edits a cell of it | **the row comes back whole** with the edit (§8.4) |
| deletes a column | edits a cell of it | **the column comes back whole** with the edit (§8.4) |
| deletes the table | edits a cell | **the table comes back whole** (§8.4) |
| deletes a column | adds a row | **the column comes back**: the new row's cell in it is a change the delete did not see (§8.4) |
| changes an alignment | changes the same | the later one wins |

### 8.3 Repairs after a batch

In `SyncApplier._repairTables`, after `_repairNesting`. Like the other repairs they depend only on the merged state, so every device makes the same fix.

1. **A part under the wrong parent** (T1), possible only through a bug or an old peer: a column or a row not under a table, a cell not under a row, become paragraphs where they are. A block that is not a part under a table or a row moves out to right after the table (as children of a media block do, nesting design §8.3 rule 6).
2. **Orphan cells** (T4): a cell whose id is not `cellId` of its row and of a column of the row's table is deleted. A cell whose column is deleted on this device but still known (its `block_clock` row is dead) stays, unseen by the editor: it reached this device before the delete reached the device that made or edited the cell, and that device keeps the column (§8.4), which comes back with its next batch. Deleting it here would turn the cell's text into a delete that knows it, and the text would be lost.

### 8.4 An edit beats a delete, for whole rows, columns and tables

Sync design §5.2 keeps a block edited during a concurrent delete, with its ancestors, and keeps a **note** whole. A table part kept alone would show badly: a row with one cell, a cell whose column is gone. So, in the same pass:

- a `table` kept is kept whole, like a note;
- a `tableRow` kept is kept whole (its cells);
- a `tableCell` kept keeps its **column**, and a `tableColumn` kept keeps its cell in every row;
- a column's live cells count as its children: a cell the delete does not cover (made or edited elsewhere, or not deleted) keeps the column, as a live child keeps its parent.

## 9. Toward databases (kept in mind)

- **Column types:** `ColumnSettings.type` (text, number, date, checkbox, choice). A cell keeps its text; the type says how to show, sort and check it.
- **Sorting and filters:** a view setting on the table block (like `todo_view` on a list of to-dos, FR-3.32), never a change of the rows' order.
- **Formulas:** a column setting computed from the row's cells, never stored in the cells.
- **Queries** (FR-8.6): `TableGrid` gives rows as records keyed by column, so a query can read a table's rows as it reads notes' properties.

## 10. Implementation steps

1. Types, `TableTree`, `TableGrid`, `ColumnSettings`; tests.
2. Editor: parts hidden, `TableBlockView` on cell blocks, keys and guards, operations, `/` "Table"; tests.
3. Markdown export, import, paste; templates and version restore; tests.
4. Sync: value types, protocol 5, §8.3 and §8.4; scenarios of §8.2 in `sync_applier_test.dart`, tables in the convergence fuzz.
5. Docs: FORMATS, CLAUDE.md, TODO, the spec.

## 11. Decisions

- 2026-12-16: one block per cell, columns as blocks, a cell's column in its id (this document), after the simulation of §1 showed that a table merged as text puts concurrent edits in the wrong cell.
