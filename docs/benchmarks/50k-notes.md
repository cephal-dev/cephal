<!-- Written by client/test/benchmark/fifty_thousand_notes_test.dart on 2026-11-25:
     50 000 notes taken at random (seed 42) from Simple English Wikipedia
     (pszemraj/simple_wikipedia, Apache-2.0), at most 6 paragraphs each;
     block vectors from onnxruntime on ia/bge-micro-onnx (equal to the Dart
     engine's). Intel i5-6200U (2015, 4 threads), Linux, `flutter test` (JIT). -->

# 50 000 notes

Machine: 4 cores, linux. `flutter test` runs Dart in JIT mode; a release build is compiled ahead of time.

## Loading

- 50000 notes, 245984 text blocks, in 50 folders: 66.5 s (752 notes/s, batched inserts with the full-text index)
- database file: 147 MB

## Home screen (FR-15.3)

- `loadBlocks` (the items of the root, sorted, and the pins): median 16.2 ms
- for comparison, reading every note and folder (50053 rows), as the home screen did before: 1805.3 ms
  - their text: 2382.8 ms
  - building the tree: 293.8 ms
- opening a folder of 1 000 notes: 112.9 ms

## Keyword search (FR-15.2, target under 100 ms)

| query | results | time |
|---|---|---|
| football | 50 | 127.8 ms |
| river | 50 | 83.2 ms |
| album | 50 | 95.3 ms |
| Paris | 50 | 58.3 ms |
| volcano | 50 | 11.4 ms |
| computer program | 50 | 15.1 ms |
| United States | 50 | 219.1 ms |
| species of | 50 | 114.9 ms |
| xylophone | 4 | 2.6 ms |
| zzzzqx | 0 | 2.0 ms |

Median 83.2 ms, slowest 219.1 ms.

- "river" in 25 000 filtered notes (a tag on half of them): 50 results, 1031.6 ms

## Semantic index (FR-7.8, FR-7.14)

- 245921 block vectors written: 56041.6 ms
- an update over 50 000 notes with nothing to embed (it checks every block, then computes the mean of each note): 47126.3 ms
- the next update, nothing changed: 3595.6 ms
- after a save, the update of that note only (one block embedded by the test embedder): 439.9 ms
- database file with the vectors: 289 MB (+142 MB)

## Semantic search (FR-7.9, FR-7.10)

- first search, reading the 50 000 note vectors into memory: 1640.4 ms

| query | best notes (similarity) | embed | search |
|---|---|---|---|
| planets that go around the sun | Kepler's laws (0.84), Saturn (0.80), Sun (disambiguation) (0.79) | 106.5 ms | 231.7 ms |
| famous football players from Brazil | Pedrinho (footballer, born 1973) (0.85), Carlos Amadeu (0.85), Zague (footballer, born 1934) (0.85) | 255.5 ms | 174.1 ms |
| a rock band from England | Damon Albarn (0.84), John Mayhew (0.84), Barry Ryan (0.84) | 108.4 ms | 370.8 ms |
| illness caused by a virus | 1889-1890 pandemic (0.92), Hong Kong flu (0.92), Severe acute respiratory syndrome (0.92) | 55.4 ms | 399.1 ms |
| how volcanoes erupt | Volcano (0.86), Mount Rinjani (0.85), Mount Batur (0.85) | 48.0 ms | 203.2 ms |
| composers of classical music | Johann Nepomuk Hummel (0.89), Johann Georg Albrechtsberger (0.89), Alex North (0.83) | 43.1 ms | 238.8 ms |
| a small town in France | Gadancourt (0.78), List of towns and villages in Northern Ireland (0.76), Oulchy-la-Ville (0.74) | 73.6 ms | 232.1 ms |
| chemical elements that are metals | Abundance of chemical elements (0.87), Unbioctium (0.86), Unbibium (0.86) | 71.7 ms | 219.6 ms |

Search without the query vector: median 232.1 ms, slowest 399.1 ms. The query vector: median 73.6 ms.

| note | related notes |
|---|---|
| North | North West England (0.77), North London (0.76), Direction (0.75) |
| Scinax baumgardneri | Scinax proboscideus (0.83), Scinax caldarum (0.82), Scinax squalirostris (0.82) |
| Tasaki Perule FC | TEPCO Mareeze (0.80), Urawa Motobuto Ladies FC (0.80), Shoko Mikami (0.79) |
| Bellefonte, Kentucky | Bellefonte, Arkansas (0.86), Bellefontaine, Ohio (0.80), Bellefontaine, Val-d'Oise (0.75) |
| Woodstock (village), Vermont | Woodstock, Vermont (0.92), Windsor County, Vermont (0.83), Bethel, Vermont (0.81) |

Related notes: median 274.5 ms.

## Dart engine on 200 blocks

- 270 ms per block on one core (about 22 words each, cut at 128 tokens)
- the whole index of 245984 blocks would take about 18.5 h in the background
- against onnxruntime on 200 blocks: lowest cosine 0.9999 (1 is identical; the stored vectors are rounded to bytes)

