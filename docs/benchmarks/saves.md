# Saves, imports and links

2026-12-22. An audit of what gets slower as the workspace or a note grows (FR-15.x).

**Setup:** a database file in WAL mode, notes of 20 blocks of 12 words, through the app's own services (`BlockDatabase`, `BlockContentDatabase`, `LinkDatabase`). Figures are medians, except "add 50 blocks, before", measured once per size. Intel i5-6200U (2015, 4 threads), Linux, `flutter test` (JIT).

## The full-text index

FTS5 finds a row by its rowid or by its words. `DELETE FROM block_content_fts WHERE block_id = ?`, run for each block written, read the whole index. `SearchIndex` now keeps the rowid of each block's entry in `search_index_row` (schema version 16).

| Blocks in the workspace | Save one block, before | after | Add 50 blocks, before | after |
|---|---|---|---|---|
| 2 000 | 4.4 ms | 5.4 ms | 123 ms | 92 ms |
| 20 000 | 8.4 ms | 3.1 ms | 346 ms | 82 ms |
| 100 000 | 31.6 ms | 3.3 ms | 1 454 ms | 82 ms |
| 250 000 | 72.0 ms | 2.8 ms | 3 513 ms | 73 ms |

The time no longer depends on the size of the workspace; at 2 000 blocks the two are close. The migration takes 0.6 s for 250 000 blocks, once.

## Links of a note

A save deleted and wrote again the links of every block of the note. It now reads them together and writes the differences.

| Blocks in the note | Before | After, nothing changed |
|---|---|---|
| 100 | 29.7 ms | 2.2 ms |
| 1 000 | 251 ms | 5.8 ms |

## Images

A 12-megapixel photo (4032 × 3024) takes 49 MB decoded whole, and Flutter's image cache holds 100 MB. `ScaledFileImage` decodes it for the size drawn: 1280 × 960, 4.9 MB, for a tile of 180 points on a screen at 3 pixels per point.

## Typing

Each key typed and each move of the caret walked the whole note, for the undo history, the lists of to-dos and the outline (`RichTextEditorState._observe`). When only the text or the caret of one block changed, only that block is looked at now; a heading, a type, a block added or moved still take the whole walk. Checked by comparing both ways at each change over the whole test suite: no difference.

The editor's own work for one key, then one move of the caret (`test/benchmark/typing_benchmark_test.dart`; the frame that follows, 4 to 9 ms here, does not depend on the length of the note):

| Blocks in the note | Key, before | after | Caret, before | after |
|---|---|---|---|---|
| 20 | 1.2 ms | 0.8 ms | 1.0 ms | 0.7 ms |
| 1 000 | 3.0 ms | 0.6 ms | 2.9 ms | 0.5 ms |
| 3 000 | 4.9 ms | 0.5 ms | 4.9 ms | 0.4 ms |

An earlier figure of 16 ms at 3 000 blocks came from another measure, not kept.

## Left

Enter adds a block, so it walks the note: 1.4 ms at 20 blocks, 5.9 ms at 3 000. Its frame draws every block on screen again: 60 to 90 ms in debug, whatever the length of the note; to measure in a release build on a phone.
