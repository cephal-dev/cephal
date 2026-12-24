# Embedding models measured

What was measured, the conclusion, and how to measure a new model. Raw numbers: [`docs/benchmarks/multilingual-models.md`](../benchmarks/multilingual-models.md) and `multilingual-models.json`. Script: `ia/embeddings/multilingual_bench.py`.

## Method

- **Six public retrieval sets**, in their MTEB versions:
  - Alloprof (French school questions, help articles);
  - Syntec (French questions on a collective agreement);
  - XPQA in French, from French to English, and from English to French (product questions);
  - SciFact (English scientific claims).
- **300 queries per set**, sampled with a fixed seed. Every text is cut at 128 tokens, as in the app.
- **Metric:** nDCG@10, from 0 to 1, higher is better. Time is measured on one CPU thread in PyTorch, on the development PC: the order between models holds, not the absolute times. The Dart code is about 15 times slower.
- **A new model** gets a `Candidate` in `multilingual_bench.py` and runs with `--models <name>`. Results are added to the `.json`.

## Results (nDCG@10)

| Model | Parameters | Layers | French (3 sets) | Across languages (2) | English (1) | Mean of 6 | ms/block | Licence |
|---|---|---|---|---|---|---|---|---|
| bge-micro-v2 (the app until 2026-12-12) | 17 M | 3 | 0.40 | 0.19 | 0.61 | 0.37 | 33 | MIT |
| potion-multilingual-128M (static) | 128 M | 0 | 0.44 | 0.32 | 0.45 | 0.40 | 1 | MIT |
| static-similarity-mrl-multilingual-v1 | 108 M | 0 | 0.48 | 0.34 | 0.50 | 0.44 | 4 | Apache 2.0 |
| paraphrase-multilingual-MiniLM-L12-v2 | 118 M | 12 | 0.45 | 0.35 | 0.48 | 0.42 | 105 | Apache 2.0 |
| multilingual-e5-small | 118 M | 12 | 0.50 | 0.36 | 0.60 | 0.47 | 103 | MIT |
| **granite-embedding-107m-multilingual (the app)** | 107 M | 6 | 0.55 | 0.41 | 0.57 | **0.50** | 56 | Apache 2.0 |
| granite-embedding-97m-multilingual-r2 | 97 M | 12 | 0.59 | 0.44 | 0.65 | 0.55 | 129 | Apache 2.0 |
| granite-embedding-278m-multilingual | 278 M | 12 | 0.58 | 0.45 | 0.59 | 0.54 | 367 | Apache 2.0 |
| multilingual-e5-base | 278 M | 12 | 0.57 | 0.39 | 0.64 | 0.52 | 378 | MIT |
| bge-m3 | 568 M | 24 | 0.64 | 0.52 | 0.56 | 0.59 | 1 886 | MIT |
| Qwen3-Embedding-0.6B | 596 M | 28 (decoder) | **0.67** | 0.50 | **0.67** | **0.61** | 2 261 | Apache 2.0 |

The last four were measured on 2026-12-13 while the PC was busy, so their times are orders of magnitude only.

- **all-MiniLM-L6-v2** was not run on the public sets. It is English-only, like bge-micro, and on the four shopping queries below it placed the expected note at 4, 9, 5 and 13.
- **EmbeddingGemma-300M** was left out: its licence (the Gemma terms) is not an open-source licence the AGPL can take.

## Reading

- **granite-107m** is the best quality for its cost, and the architecture `bert.dart` already ran (a BERT, with the XLM-R position offset and first-token pooling). Its vocabulary is cut to French and English, which takes the download from 214 MB to 65 MB with the same scores (`ia/embeddings/granite_fr_en.py`).
- **granite-97m-r2** is better (0.55) at 2.3 times the time. It is a ModernBERT (rotary positions, GeGLU, local and global attention), so it needs new Dart code.
- **granite-278m and e5-base** gain 3 to 6 % for 7 times the time: not worth it.
- **bge-m3 and Qwen3-Embedding-0.6B** are the clear step up, +18 % and +21 %, but they take about 2 s per block on one core in PyTorch, so hours to index a few thousand notes in Dart, and more on a phone. Qwen3 is a decoder: it would need a decoder in Dart, or a native library such as llama.cpp (MIT).
- **The way to get closer to Qwen3 at granite's cost** is to distil it into granite: [DISTILLATION.md](DISTILLATION.md).

## A check on real notes

Four queries on the developer's own notes (about 20 notes, run on the PC only): "liste de course", "courses à faire", "ce que je dois acheter", "acheter à manger". The expected note is a dictated shopping list. The place it got, block by block as the app embeds:

| Model | Places |
|---|---|
| granite-107m (the app) | 5, 6, 3, 5 |
| all-MiniLM-L6-v2 | 4, 9, 5, 13 |
| Qwen3-Embedding-0.6B | best of the models tried |

Part of the weak ranking comes from how notes are cut rather than from the model. With granite-107m and a better cut, the same note comes 2, 1, 1, 1 ([CHUNKING.md](CHUNKING.md)).

## Rules for a new model

- **Licence.** Open source and AGPL-compatible: Apache 2.0 or MIT. No "terms of use" licences.
- **No query prefix**, or one known and fixed. The app embeds queries and blocks alike, except for the prefix.
- **Reference vectors.** The Dart output must equal PyTorch: cosine above 0.99999 on reference texts, as checked by `test/semantic_granite_test.dart`.
- **Shipping.** A new `ModelStore.modelName` retires the old folder, and every vector is computed again. The least similarity of a match (`defaultMinSimilarity`, `relatedMinSimilarity`) and the points of the percentage shown (`SimilarityScale`) is calibrated again for the new model, so that the same share of unrelated pairs gets through.
