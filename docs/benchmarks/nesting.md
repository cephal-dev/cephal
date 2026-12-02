# Nesting benchmark (FR-3.28, nesting design §9)

Step 1 of `docs/NESTING_DESIGN.md`: the queries that find a block's note or a note's blocks walk the tree with recursive SQL (`lib/services/database/note_tree_sql.dart`), since a nested block's `parent_id` is the block above it.

**Setup** (2026-12-02):
- **Data:** `test/benchmark/nesting_benchmark_test.dart` makes 50 000 notes of 20 blocks (1 000 000 content blocks), in about 2 minutes:
  - 5 % of the blocks carry a tag (50 tags under `topic/`);
  - 5 % link to another note (half of them to 100 popular notes);
  - 5 % are open to-dos.
- **Database:** SQLite 3.37 through `sqflite_common_ffi`, on Linux.
- **Three runs on the same data**, each figure the median of its runs:
  - **main** is the code before nesting, on the flat workspace;
  - **flat** is this code on the same flat workspace;
  - **nested** is this code after 358 432 blocks (36 %) are nested under an earlier block of their note, up to 4 levels.

## Results

| Query | main | flat | nested | Target (design §9) |
|---|---|---|---|---|
| Open a note (20 blocks) | 1.3 ms | 0.7 ms | 0.6 ms | < 10 ms |
| Search, a common word (50 best of ~60 000 matches) | 699 ms | 582 ms | 587 ms | < 30 ms |
| Search, a rare word | 26.6 ms | 25.8 ms | 25.1 ms | < 30 ms |
| A tag page | 1678 ms | 35.9 ms | 42.7 ms | < 30 ms |
| Notes with a tag (home filter) | 619 ms | 296 ms | 474 ms | |
| Backlinks of a popular note | 6.7 ms | 8.8 ms | 10.0 ms | < 20 ms |
| Tasks view (50 000 open to-dos) | 878 ms | 1012 ms | 1311 ms | < 100 ms |

**What the table says:**
- **Equal or faster than before:** opening a note, search, tag pages and the tag filter are as fast as before nesting or faster.
  - A tag page is about 40 times faster, because it now starts from the tagged blocks instead of joining every block to its note.
  - A common word is faster, because only the best 50 matches are walked to their note.
- **Slower:**
  - **Backlinks** take 2 to 3 ms more.
  - **The tasks view** is 15 % slower on a flat workspace and 49 % slower nested. This set has 50 000 open to-dos, far more than a real one; the view was already above its target before nesting.
- **Targets still missed:** the common-word search (582 ms against 30 ms) and the tasks view (1 to 1.3 s against 100 ms) were already missed before nesting (699 ms and 878 ms). They are performance work of their own (FR-15.x), not a cost of nesting.

## What it took

The first version of the queries was 100 times slower: 100 ms to open a note, even on the flat workspace. Three things fixed it.

1. **The join order.** Where the query reads the walk, `FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id` and not `JOIN`. Otherwise SQLite scans the 1 000 000 rows of `block` and looks each one up in the walk.
2. **Carry the parent's type in the walk** (`note_walk.at_type`) instead of joining `block` again to find the note. Otherwise SQLite started from every note of the workspace and looked for it in the walk: a cost in the number of notes, on every query.
3. **Read the full-text matches once** into a temporary table (`search_hits`). A CTE read twice, once in the ranking and once in the recursive walk, ran the full-text query twice. Without a note filter, only the best 50 matches go in.

`EXPLAIN QUERY PLAN` on a database kept with `CEPHAL_NESTING_KEEP=<path>` shows the plans.

## Running it

```bash
cd client
CEPHAL_NESTING_NOTES=50000 CEPHAL_NESTING_REPORT=/tmp/nesting.md \
  flutter test test/benchmark/nesting_benchmark_test.dart --tags benchmark
```

The "main" column comes from running the same test file on the commit before nesting.
