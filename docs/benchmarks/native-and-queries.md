# Native code and heavy queries

2026-12-25. What moved out of Dart, what the database reads less of (FR-15.x), and what did not get faster.

**Setup:** Intel i5-6200U (2015, 4 threads), Linux, `flutter test` (Dart in JIT mode, a release build is compiled ahead of time). The database is made from Simple English Wikipedia: 50 000 notes, 246 000 blocks, with 100 000 links, 60 000 tags and 50 000 to-dos put at random. Each figure is the best of several runs, before and after run in turn on the same data.

## Queries

`test/benchmark/queries_benchmark_test.dart`, with `CEPHAL_QUERIES_DIR` set to the folder of such a database.

| Reading | Before | After |
|---|---|---|
| Search "football" (5 400 matches) | 50 ms | 15 ms |
| Search "United States" (9 100) | 79 ms | 24 ms |
| Search "the" (109 000) | 440 ms | 189 ms |
| Search "xylophone" (4) | 5 ms | 4 ms |
| Search "river" among 25 000 notes | 412 ms | 99 ms |
| Graph of the most linked note (183 nodes) | 524 ms | 30 ms |
| Graph of an ordinary note (8 nodes) | 510 ms | 19 ms |
| Tasks view, 50 000 open to-dos | 1 343 ms | 1 041 ms |
| Global graph, 500 nodes drawn | 1 930 ms | 1 697 ms |

- **Search:** the ranking read the block of each match for its type. The weight of a match is now next to the rowid of its entry (`search_index_row.weight`, schema version 17), and the text is read for the 50 shown only. The same 50 results, checked on five searches.
- **Graph of a note:** it first worked out the note of every linked, referenced or tagged block of the workspace. It now does it for the blocks around the note.
- **Tasks:** the view read every tag of the workspace. With 2 000 to-dos, its queries take about 19 ms of computing instead of 100; at 50 000 what is left is mostly Dart.
- **Memory of SQLite:** 32 MB, 8 on a phone, instead of 2, and temporary tables in memory. It spares calls to the system more than computing.

**The global graph** did not get much faster. Ten statements share its time, each reading or sorting 50 000 to 260 000 rows by long text ids. Tried and given up: numbers instead of ids (the lookups by id remain), other join orders. Counting the links of each note at each save would avoid the work, for a cost at each save.

## Encryption, in Rust

`client/rust/`, on the RustCrypto libraries. In MB/s:

| | Dart | Rust |
|---|---|---|
| ChaCha20-Poly1305 (sync), messages of 64 KB | 17 | 516 |
| AES-256-GCM (vault) | 6 | 655 |
| SHA-256 (files) | 46 | 152 |
| Connection between two devices, both ends on one thread | 4 | about 50 |

Argon2id for the vault's code (64 MiB, 3 passes): 250 ms instead of 1 657.

The connection is far from the speed of the encryption: the sockets, a flush after each frame, and both ends on one thread. A Wi-Fi is often slower than that.

## Loops in C

`client/native/kernels.c`.

| | Dart | C |
|---|---|---|
| Layout of a graph of 500 nodes and 900 edges | 313 ms | 77 ms |
| A query against the vectors of 50 000 notes, the 100 closest | 163 ms | 12 ms |

The second also stopped sorting the 50 000 notes. The two layouts differ a little, single precision in place of double: the mean distance to the middle is 870 against 865.

## Not measured

On a phone, nothing yet: neither these times, nor the ARM code of the encryption beyond its test vectors.
