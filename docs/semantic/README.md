# Semantic search: where it stands and where to restart

Semantic search finds notes by meaning (FR-7.8 to FR-7.17). It is off by default. Everything runs on the device: the model is downloaded once, and no text leaves the device.

This folder keeps what was learned, so that later work starts from it rather than from scratch.

| File | What it holds |
|---|---|
| [README.md](README.md) | This page: how it works today, the decisions so far and their dates, and what is open |
| [MODELS.md](MODELS.md) | Every embedding model measured, why granite-97m-r2 was chosen, and what bigger models would bring |
| [CHUNKING.md](CHUNKING.md) | How notes are cut into texts before they are embedded: today's cut, the known strategies, the measures, and the cut proposed |
| [DISTILLATION.md](DISTILLATION.md) | The spec of a fine-tuned and distilled granite (Qwen3 as the teacher), with late chunking |

Raw measures stay in [`docs/benchmarks/`](../benchmarks/):

- [`multilingual-models.md`](../benchmarks/multilingual-models.md) and its `.json`: the models on public sets;
- [`chunking.json`](../benchmarks/chunking.json): the ways of cutting notes;
- [`50k-notes.md`](../benchmarks/50k-notes.md): search speed at 50 000 notes.

The scripts are in [`ia/embeddings/`](../../ia/embeddings/): `multilingual_bench.py`, `chunking_bench.py` and `granite_fr_en.py`.

## How it works today

1. **Model.** granite-embedding-97m-multilingual-r2 (IBM, Apache 2.0), with its vocabulary cut to French and English (100 319 of 180 000 pieces) and its weights rounded to 8 bits. It is a ModernBERT with 12 layers and 384 dimensions, and a text's vector is its first token's output.
   - The download is 73 MB: `model.safetensors` + `tokenizer.json`, pinned to one commit of `simpet/granite-embedding-97m-r2-fr-en`, with each file's SHA-256 checked (`ModelStore`).
   - Code: `lib/semantic/modern_bert.dart` (the layers), `lib/native/kernels.dart` and `native/kernels.c` (the inner loops, in C, with the same in Dart to fall back on), `byte_pair.dart` (the tokenizer), `embedder.dart` (one background isolate).
2. **What is embedded.** Each note is cut into passages of at most **128 tokens** (`NoteChunker`, `lib/semantic/note_chunks.dart`), one vector each. See [CHUNKING.md](CHUNKING.md) §6.
   - Text blocks are read: paragraph, headings, list item, quote, to-do (`SemanticIndex.textTypes`), without their markup (`SemanticText.prepare`). A block with fewer than 3 letters or digits is skipped (`worthEmbedding`).
   - Consecutive blocks are packed, with "Title › Heading › " in front; a heading starts a passage; a long block is cut at sentence ends; no overlap.
   - Images, PDFs and files in a note are read by their extracted text, cut on their own, with their file name in front.
3. **Storage.** `chunk_embedding` holds one int8 vector per passage (`Vectors.quantize`) and the blocks it reads. `note_embedding` holds the mean per note, kept in memory. `semantic_note` holds a fingerprint of each note's blocks.
   - The vectors are not synced: each device computes its own.
   - Turning the feature off deletes them.
4. **Updates.** After each save (`requestUpdate`) the note is cut again; a full check every 2 minutes cuts again the notes whose fingerprint changed. Only passages whose text changed are embedded again (hash of the passage, `textHash`). This runs in the background, 8 passages at a time.
5. **Search.**
   1. Every note is scored by its mean vector.
   2. The best 50 to 200 notes are kept.
   3. Each kept note is ranked by its best passage (`SemanticIndex._matches`).

   A match must reach a similarity of at least 0.73 (`defaultMinSimilarity`). Each result shows the block of its passage that shares most words with the query, and a percentage (FR-7.12).
6. **Hybrid search.** The home search merges keyword results (FTS5, bm25) and meaning results by reciprocal rank fusion (`HybridSearch.fuse`, k = 60). The words never wait for the meaning.
7. **Related notes.** Notes are compared by their mean vectors (`SemanticIndex.related`, FR-7.10). A related note must reach 0.80 (`relatedMinSimilarity`), more than a search match: nothing was asked, so nothing is better than a note that has nothing to do with it.

8. **The percentage shown** (`SimilarityScale`, FR-7.12) is not the cosine. Every vector of the model has a large part in common with all the others, so two texts with nothing to share have a cosine around 0.75, not 0. The cosine goes through a curve that never changes the order: 5 % for the median of unrelated texts, 65 % for the median of related ones, 100 % for the same text, straight lines between.

   Measured on 2026-12-24 with the app's model, on 300 articles of the French Wikipedia with three paragraphs each; "related" is a paragraph of the same article, "unrelated" one of another (3 600 pairs):

   | Compared | Unrelated: median, 95th centile | Related: 5th centile, median | Right order (AUC) |
   |---|---|---|---|
   | Two paragraphs against a third (related notes) | 0.75, 0.82 | 0.80, 0.87 | 0.978 |
   | A title against a paragraph (search) | 0.71, 0.78 | 0.72, 0.81 | 0.930 |

   granite-107m, the model before, ordered these pairs as well (0.979 and 0.938): the gain of granite-97m-r2 is on questions ([MODELS.md](MODELS.md)), not here. The least similarities let through the same share of unrelated pairs as with it: 10 % for a related note (0.65 before; 95 % of the related ones are kept, against 97 %), 27 % for a match (0.53 before; 91 % against 94 %).

   Taking the common part out of the vectors (subtracting their mean) puts unrelated texts at 0 too, but hardly orders better (AUC 0.984 and 0.943), and the mean would have to be kept up to date with the notes. Calibrating on human ratings of similarity would be the next step ([Tacheny 2026](https://arxiv.org/abs/2601.16907)); Wikipedia's paragraphs are longer and cleaner than notes.

## Decisions so far

| Date | Decision | Why |
|---|---|---|
| 2026-11 | bge-micro-v2, in plain Dart, downloaded on first use | Small and fast, no native library; English only |
| 2026-12-12 | granite-107m cut to French and English replaces it | bge-micro is weak in French and fails across languages ([MODELS.md](MODELS.md)) |
| 2026-12-13 | Keep granite-107m; do not ship a bigger model | Qwen3-Embedding-0.6B is 21 % better, but 40 times slower and 6 times bigger |
| 2026-12-13 | Spec of a distilled granite (Qwen3 as teacher) | Get part of Qwen3's quality at granite's cost ([DISTILLATION.md](DISTILLATION.md)) |
| 2026-12-13 | Measure how notes are cut before distilling | A cheap gain, and the cut sets the format of the training texts ([CHUNKING.md](CHUNKING.md)) |
| 2026-12-13 | Cut adopted: blocks packed up to 128 tokens, the title in front, no overlap | Better than today on every set measured; overlap never helped ([CHUNKING.md](CHUNKING.md) §5) |
| 2026-12-24 | granite-97m-r2 replaces granite-107m, and the inner loops go to C | 9 % better on questions, and with the C code three times faster than granite-107m was in Dart ([MODELS.md](MODELS.md)) |

## Open, in the order proposed

1. **A test set of the user's own notes** (about 50 queries, kept on the PC): to decide the blend with the note's mean, and 128 or 256 tokens ([CHUNKING.md](CHUNKING.md) §6). The cut itself shipped on 2026-12-13.
2. **Time granite on phones** (iPhone, mid-range Android). It has never been measured there.
3. ~~**A faster matrix product**~~ (done on 2026-12-24, `native/kernels.c`).
4. **Measure again once the transcript refiner ships** (voice notes, FR-9.7): dictated notes will be cleaner text, which may change both the cut and the models' ranks. Same scripts, same sets, plus the private test set.
5. **Distillation**, with late chunking as its second step: [DISTILLATION.md](DISTILLATION.md).
6. **FR-7.15 to FR-7.17**: Rediscover, suggested links, duplicates.
