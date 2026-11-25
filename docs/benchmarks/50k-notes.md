<!-- Written by client/test/benchmark/fifty_thousand_notes_test.dart on 2026-11-25:
     50 000 notes taken at random (seed 42) from Simple English Wikipedia
     (pszemraj/simple_wikipedia, Apache-2.0), at most 6 paragraphs each;
     block vectors from onnxruntime on ia/bge-micro-onnx (equal to the Dart
     engine's). Intel i5-6200U (2015, 4 threads), Linux, `flutter test` (JIT). -->

# 50 000 notes

Machine: 4 cores, linux. `flutter test` runs Dart in JIT mode; a release build is compiled ahead of time.

## Loading

- 50000 notes, 245984 text blocks, in 50 folders: 65.9 s (758 notes/s, batched inserts with the full-text index)
- database file: 147 MB

## Home screen (FR-15.3)

- `loadBlocks` (the items of the root, sorted, and the pins): median 14.3 ms
- for comparison, reading every note and folder (50053 rows), as the home screen did before: 1900.2 ms
  - their text: 2412.0 ms
  - building the tree: 387.7 ms
- opening a folder of 1 000 notes: 108.9 ms

## Keyword search (FR-15.2, target under 100 ms)

| query | results | time |
|---|---|---|
| football | 50 | 128.6 ms |
| river | 50 | 89.9 ms |
| album | 50 | 76.0 ms |
| Paris | 50 | 56.4 ms |
| volcano | 50 | 14.8 ms |
| computer program | 50 | 14.3 ms |
| United States | 50 | 221.4 ms |
| species of | 50 | 122.5 ms |
| xylophone | 4 | 2.7 ms |
| zzzzqx | 0 | 2.1 ms |

Median 76.0 ms, slowest 221.4 ms.

- "river" in 25 000 filtered notes (a tag on half of them): 50 results, 1173.4 ms

## Semantic index (FR-7.8, FR-7.14)

- 245921 block vectors written: 54986.8 ms
- an update over 50 000 notes with nothing to embed (it checks every block, then computes the mean of each note): 46868.7 ms
- the next update, nothing changed: 3827.7 ms
- after a save, the update of that note only (one block embedded by the test embedder): 400.7 ms
- database file with the vectors: 289 MB (+142 MB)

## Semantic search (FR-7.9, FR-7.10)

- first search, reading the 50 000 note vectors into memory: 1733.3 ms

| query | best notes (similarity) | embed | search |
|---|---|---|---|
| planets that go around the sun | Kepler's laws (0.84), Saturn (0.80), Sun (disambiguation) (0.79) | 79.7 ms | 267.2 ms |
| famous football players from Brazil | Pedrinho (footballer, born 1973) (0.85), Carlos Amadeu (0.85), Zague (footballer, born 1934) (0.85) | 117.2 ms | 199.4 ms |
| a rock band from England | Damon Albarn (0.84), John Mayhew (0.84), Barry Ryan (0.84) | 56.6 ms | 310.2 ms |
| illness caused by a virus | 1889-1890 pandemic (0.92), Hong Kong flu (0.92), Severe acute respiratory syndrome (0.92) | 124.5 ms | 202.1 ms |
| how volcanoes erupt | Volcano (0.86), Mount Rinjani (0.85), Mount Batur (0.85) | 44.3 ms | 283.4 ms |
| composers of classical music | Johann Nepomuk Hummel (0.89), Johann Georg Albrechtsberger (0.89), Alex North (0.83) | 39.1 ms | 228.2 ms |
| a small town in France | Gadancourt (0.78), List of towns and villages in Northern Ireland (0.76), Oulchy-la-Ville (0.74) | 58.0 ms | 230.5 ms |
| chemical elements that are metals | Abundance of chemical elements (0.87), Unbioctium (0.86), Unbibium (0.86) | 58.3 ms | 228.5 ms |

Search without the query vector: median 230.5 ms, slowest 310.2 ms. The query vector: median 58.3 ms.

| note | related notes |
|---|---|
| North | North West England (0.77), North London (0.76), Direction (0.75) |
| Scinax baumgardneri | Scinax proboscideus (0.83), Scinax caldarum (0.82), Scinax squalirostris (0.82) |
| Tasaki Perule FC | TEPCO Mareeze (0.80), Urawa Motobuto Ladies FC (0.80), Shoko Mikami (0.79) |
| Bellefonte, Kentucky | Bellefonte, Arkansas (0.86), Bellefontaine, Ohio (0.80), Bellefontaine, Val-d'Oise (0.75) |
| Woodstock (village), Vermont | Woodstock, Vermont (0.92), Windsor County, Vermont (0.83), Bethel, Vermont (0.81) |

Related notes: median 247.7 ms.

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

- 261 ms per block on one core (about 22 words each, cut at 128 tokens)
- the whole index of 245984 blocks would take about 17.8 h in the background
- against onnxruntime on 200 blocks: lowest cosine 0.9999 (1 is identical; the stored vectors are rounded to bytes)

