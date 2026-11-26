# Merge engine (sync design step 3)

Measured on 2026-11-26 on the 2015 laptop of the other reports, on the 50 000 Wikipedia notes of `CEPHAL_BENCH_DIR` (295 984 blocks), with `client/test/benchmark/sync_applier_benchmark_test.dart`. Both devices are databases in one process: no network.

## First sync of the whole workspace to an empty device

- **Collecting** every block, property and tombstone the other device lacks: 9.7 s.
- **Applying** it: 135.6 s, in one transaction. By phase:

| Phase | Time |
|---|---|
| versions of the notes touched (`before-sync`) | 2.2 s |
| blocks: merge | 38.0 s |
| blocks: writing the rows (multi-row inserts) | 43.8 s |
| note titles | 11.2 s |
| cycles | 6.4 s |
| duplicate titles | 1.2 s |
| search, tags, references, links | 32.2 s |
| record of the merge's own fixes | 0.003 s |

The first version took more than an hour. Most of the gain came from three changes:

- **Batched writes.** One statement costs about 0.1 ms in sqflite, so the rows now go out as batches and as `INSERT` statements of many rows.
- **No delete from the full-text index for a new block.** `block_content_fts` does not index `block_id`, so a delete by block id reads the whole table.
- **Titles, links and cycles in bulk.** Each is now read once for all blocks, instead of once per block.

What is left is mostly the cost of the rows themselves: about 1.2 million rows in `block`, `block_content`, `block_clock` and `block_text`, plus the derived rows. In step 5 a snapshot will go in batches of about 500 blocks (§7.4), so the app stays responsive and an interrupted first sync resumes.

## A session after one edit

- **Collecting:** 100 ms. One block, found through the index on `max_stamp`.
- **Applying:** 585 ms. Most of it (387 ms) is the search entry of the changed block: the delete by `block_id` reads the whole full-text index, as it does today at every save of the editor (`BlockContentDatabase._upsertFts`). Fixing it means a mapping from block id to the FTS rowid (or an indexed column), for the editor as well. It is noted in `TODO.md` and left to its own change.

## Correctness

- **`client/test/sync/sync_applier_test.dart`:** one scenario per rule of §5, with two databases.
- **`client/test/sync/sync_convergence_test.dart`:** three replicas, random changes, and syncs between random pairs. The changes are text edits, new and deleted blocks, moves, notes and folders created, trashed and restored, properties and type changes. Afterwards every replica shows the same, no block lacks its parent, no folder is inside itself, and the recorder matches the live tables.
  - **Runs:** 12 seeds in CI, and 200 here (`CEPHAL_SYNC_FUZZ_ROUNDS`).
  - **What it found:**
    - text doubled by a restore from the trash;
    - a merged text with a stamp that hid half of it (§5.9);
    - properties lost while their block was deleted;
    - a newer position lost when a block came back through a device that knew less. The fix was that a deleted block keeps its whole state (§4.5).
