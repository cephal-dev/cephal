<!-- Written by client/test/benchmark/fifty_thousand_notes_test.dart on 2026-11-25:
     50 000 notes taken at random (seed 42) from Simple English Wikipedia
     (pszemraj/simple_wikipedia, Apache-2.0), at most 6 paragraphs each;
     block vectors from onnxruntime on ia/embeddings/bge-micro-onnx (equal to the Dart
     engine's). Intel i5-6200U (2015, 4 threads), Linux, `flutter test` (JIT). -->

# 50 000 notes

Machine: 4 cores, linux. `flutter test` runs Dart in JIT mode; a release build is compiled ahead of time.

## Loading

- 50000 notes, 245984 text blocks, in 50 folders: 67.5 s (740 notes/s, batched inserts with the full-text index)
- database file: 147 MB

## Home screen (FR-15.3)

- `loadBlocks` (the items of the root, sorted, and the pins): median 15.4 ms
- for comparison, reading every note and folder (50053 rows), as the home screen did before: 2238.7 ms
  - their text: 2395.2 ms
  - building the tree: 467.0 ms
- opening a folder of 1 000 notes: 107.8 ms

## Keyword search (FR-15.2, target under 100 ms)

| query | results | time |
|---|---|---|
| football | 50 | 195.3 ms |
| river | 50 | 119.8 ms |
| album | 50 | 95.1 ms |
| Paris | 50 | 62.3 ms |
| volcano | 50 | 19.0 ms |
| computer program | 50 | 19.3 ms |
| United States | 50 | 240.1 ms |
| species of | 50 | 117.6 ms |
| xylophone | 4 | 4.0 ms |
| zzzzqx | 0 | 2.5 ms |

Median 95.1 ms, slowest 240.1 ms.

- "river" in 25 000 filtered notes (a tag on half of them): 50 results, 974.9 ms

## Graph (FR-8.1, FR-8.2, FR-8.5)

- 100000 links and one of 200 tags per note, added
- global graph, sampled: 300 notes and 200 tags of 50002 notes, 469 edges: 3667.3 ms
- filtered on one tag: 250 notes: 208.7 ms
- filtered on the last 7 days (50002 notes): 3720.4 ms
- its layout: 1291.4 ms (1254.7 ms in an isolate, off the UI thread)
- local graph of a hub, 1 level: 141 notes, 201 edges: 69.5 ms, layout 184.5 ms
- local graph of a hub, 2 levels: 473 notes, 942 edges: 152.2 ms, layout 1532.2 ms
- local graph of an ordinary note, 2 levels: 16 notes, 22 edges: 47.6 ms, layout 65.7 ms

## Semantic index (FR-7.8, FR-7.14)

- 245921 block vectors written: 56307.4 ms
- an update over 50 000 notes with nothing to embed (it checks every block, then computes the mean of each note): 46218.7 ms
- the next update, nothing changed: 3719.2 ms
- after a save, the update of that note only (one block embedded by the test embedder): 387.4 ms
- database file with the vectors: 303 MB (+155 MB)

## Semantic search (FR-7.9, FR-7.10)

- first search, reading the 50 000 note vectors into memory: 1664.6 ms

| query | best notes (similarity) | embed | search |
|---|---|---|---|
| planets that go around the sun | Kepler's laws (0.84), Saturn (0.80), Sun (disambiguation) (0.79) | 84.1 ms | 296.8 ms |
| famous football players from Brazil | Pedrinho (footballer, born 1973) (0.85), Carlos Amadeu (0.85), Zague (footballer, born 1934) (0.85) | 138.2 ms | 179.8 ms |
| a rock band from England | Damon Albarn (0.84), John Mayhew (0.84), Barry Ryan (0.84) | 60.5 ms | 268.6 ms |
| illness caused by a virus | 1889-1890 pandemic (0.92), Hong Kong flu (0.92), Severe acute respiratory syndrome (0.92) | 76.5 ms | 213.2 ms |
| how volcanoes erupt | Volcano (0.86), Mount Rinjani (0.85), Mount Batur (0.85) | 48.2 ms | 265.4 ms |
| composers of classical music | Johann Nepomuk Hummel (0.89), Johann Georg Albrechtsberger (0.89), Alex North (0.83) | 40.6 ms | 417.0 ms |
| a small town in France | Gadancourt (0.78), List of towns and villages in Northern Ireland (0.76), Oulchy-la-Ville (0.74) | 63.5 ms | 270.8 ms |
| chemical elements that are metals | Abundance of chemical elements (0.87), Unbioctium (0.86), Unbibium (0.86) | 71.0 ms | 226.2 ms |

Search without the query vector: median 268.6 ms, slowest 417.0 ms. The query vector: median 71.0 ms.

| note | related notes |
|---|---|
| North | North West England (0.77), North London (0.76), Direction (0.75) |
| Scinax baumgardneri | Scinax proboscideus (0.83), Scinax caldarum (0.82), Scinax squalirostris (0.82) |
| Tasaki Perule FC | TEPCO Mareeze (0.80), Urawa Motobuto Ladies FC (0.80), Shoko Mikami (0.79) |
| Bellefonte, Kentucky | Bellefonte, Arkansas (0.86), Bellefontaine, Ohio (0.80), Bellefontaine, Val-d'Oise (0.75) |
| Woodstock (village), Vermont | Woodstock, Vermont (0.92), Windsor County, Vermont (0.83), Bethel, Vermont (0.81) |

Related notes: median 238.5 ms.

## Hybrid search: which finds the right note (FR-7.9)

30 queries written by hand, each with the note that answers it. Hit@1 and hit@5: share of queries whose note is first, or in the first five; MRR: mean of 1 / rank (0 past rank 10).

| method | exact name | rephrased | mixed | all |
|---|---|---|---|---|
| bm25 | 90 % / 90 % / 0.90 | 0 % / 0 % / 0.00 | 70 % / 90 % / 0.77 | 53 % / 60 % / 0.56 |
| semantic | 100 % / 100 % / 1.00 | 40 % / 70 % / 0.56 | 70 % / 90 % / 0.79 | 70 % / 87 % / 0.78 |
| hybrid 0.5 | 100 % / 100 % / 1.00 | 40 % / 70 % / 0.56 | 100 % / 100 % / 1.00 | 80 % / 90 % / 0.85 |
| hybrid 0.8 (used) | 100 % / 100 % / 1.00 | 40 % / 70 % / 0.56 | 100 % / 100 % / 1.00 | 80 % / 90 % / 0.85 |
| hybrid 1.0 | 100 % / 100 % / 1.00 | 40 % / 70 % / 0.56 | 100 % / 100 % / 1.00 | 80 % / 90 % / 0.85 |
| hybrid 1.5 | 100 % / 100 % / 1.00 | 40 % / 70 % / 0.56 | 100 % / 100 % / 1.00 | 80 % / 90 % / 0.85 |

Each cell: hit@1 / hit@5 / MRR. "hybrid w": meaning weighs w, words 1.

Not in the first five with the hybrid search:

- "the biggest gas giant" → Jupiter: hybrid rank 7
- "birds that swim but cannot fly" → Penguin: hybrid rank 7
- "two-wheeled vehicle you pedal" → Bicycle: hybrid rank 14

## Dart engine on 200 blocks

- 262 ms per block on one core (about 22 words each, cut at 128 tokens)
- the whole index of 245984 blocks would take about 17.9 h in the background
- against onnxruntime on 200 blocks: lowest cosine 0.9999 (1 is identical; the stored vectors are rounded to bytes)

