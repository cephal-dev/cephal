# Small multilingual embedding models on French and English

2026-12-12. The first half of "A model that knows French" (`TODO.md`): measure before choosing. Script: `ia/embeddings/multilingual_bench.py`; raw numbers: `multilingual-models.json` beside this file.

## What was measured

Public retrieval sets only, in their MTEB versions on Hugging Face; no note of the user's was read.

| Set | Language | Queries | Passages |
|---|---|---|---|
| Alloprof | French school questions, help articles | 300 of 2 316 | 2 556 |
| Syntec | French questions on a collective agreement | 100 | 90 |
| XPQA FR | French product questions and answers | 300 of 749 | 1 548 |
| XPQA FR→EN | French questions, English answers | 300 of 749 | 1 674 |
| XPQA EN→FR | English questions, French answers | 300 of 749 | 1 548 |
| SciFact | English scientific claims and abstracts | 300 | 5 183 |

Every text is cut at 128 tokens, as the app does (`LocalEmbedder.maxTokens`), and the whole set is searched by cosine similarity. Queries are sampled with a fixed seed.

- **hit@1**: the right passage comes first; **nDCG@10**: how high the right passages come in the first ten. Higher is better.
- **ms/block**: one Alloprof passage at a time on one CPU thread, PyTorch float32, on the development PC (4 cores, no GPU), the mean of 200 passages. The app computes in Dart, one block at a time in an isolate: the order between models holds, not the absolute times. Phone times are still to measure.

## Results

hit@1 / nDCG@10.

| Model | Layers | Vocabulary | ms/block | Alloprof | Syntec | XPQA FR | XPQA FR→EN | XPQA EN→FR | SciFact |
|---|---|---|---|---|---|---|---|---|---|
| bge-micro (the app today) | 3 | 30 522 | 33 | 0.09 / 0.18 | 0.44 / 0.57 | 0.42 / 0.46 | 0.08 / 0.11 | 0.22 / 0.27 | 0.49 / 0.61 |
| potion-multilingual-128M | 0 | 500 353 | 1 | 0.08 / 0.18 | 0.38 / 0.61 | 0.48 / 0.52 | 0.19 / 0.23 | 0.34 / 0.42 | 0.33 / 0.45 |
| static-similarity-mrl-multilingual-v1 | 0 | 105 879 | 4 | 0.12 / 0.24 | 0.48 / 0.66 | 0.51 / 0.55 | 0.20 / 0.24 | 0.38 / 0.44 | 0.40 / 0.50 |
| paraphrase-multilingual-MiniLM-L12-v2 | 12 | 250 037 | 105 | 0.11 / 0.24 | 0.45 / 0.66 | 0.39 / 0.44 | 0.23 / 0.27 | 0.38 / 0.42 | 0.39 / 0.48 |
| multilingual-e5-small | 12 | 250 037 | 103 | 0.13 / 0.26 | 0.49 / 0.67 | 0.55 / 0.57 | 0.21 / 0.26 | 0.43 / 0.46 | 0.49 / 0.60 |
| granite-embedding-107m-multilingual | 6 | 250 002 | 56 | 0.18 / 0.32 | **0.63 / 0.79** | 0.50 / 0.54 | 0.26 / 0.31 | 0.44 / 0.51 | 0.47 / 0.57 |
| granite-embedding-97m-multilingual-r2 | 12 | 180 000 | 129 | **0.22 / 0.36** | 0.56 / 0.77 | **0.62 / 0.66** | **0.26 / 0.33** | **0.47 / 0.55** | **0.53 / 0.65** |

Mean nDCG@10 by kind:

| Model | French (3 sets) | Across languages (2) | English (1) | ms/block |
|---|---|---|---|---|
| bge-micro | 0.40 | 0.19 | 0.61 | 33 |
| potion-multilingual | 0.44 | 0.32 | 0.45 | 1 |
| static-mrl-multilingual | 0.48 | 0.34 | 0.50 | 4 |
| paraphrase-multi-MiniLM | 0.45 | 0.35 | 0.48 | 105 |
| multilingual-e5-small | 0.50 | 0.36 | 0.60 | 103 |
| granite-107m-multilingual | 0.55 | 0.41 | 0.57 | 56 |
| granite-97m-multilingual-r2 | **0.59** | **0.44** | **0.65** | 129 |

## Reading

- **bge-micro fails across languages** (0.11 from French questions to English answers) and is the weakest in French; it stays good in English.
- **granite-97m-r2** (IBM, Apache 2.0, 2026) is the best on every kind, English included, but costs four times bge-micro per block and is a ModernBERT (rotary positions, GeGLU, local and global attention): new Dart code.
- **granite-107m** (IBM, Apache 2.0) has the best quality for its cost: 6 layers, 56 ms, second everywhere, first on Syntec. It is an XLM-RoBERTa, the architecture of `bert.dart` apart from the position offset; it needs a SentencePiece (unigram) tokenizer in Dart.
- **multilingual-e5-small**, the favourite of the plan, is behind both granite models at twice the cost of granite-107m.
- **The static models** are better than bge-micro in French and across languages at a tenth of its cost, but weaker in English; a fallback for slow phones, not the first choice.
- **EmbeddingGemma-300M** was left out: its licence (Gemma terms, accepted on Hugging Face) is not an open-source licence the AGPL can take.

## Size

The vocabulary makes the size: 250 000 pieces × 384 dimensions is 384 MB in float32. French and English use few of them: the texts of these six sets (17 562 texts, 4.8 million tokens) use 27 378 distinct pieces of granite-107m's vocabulary. Cut to the pieces French and English use (likely 40 000 to 60 000 on a larger corpus such as Wikipedia), the table is 30 to 45 MB in float16, 15 to 25 MB in int8, with the same vectors for those texts.

## Next

1. Time granite-107m on the iPhone and a mid-range Android (Dart, one block, 128 tokens): the choice depends on it.
2. If it is fast enough: adopt it with a cut vocabulary (SentencePiece tokenizer in Dart, reference vectors from PyTorch as for bge-micro, a full reindex when the model changes).
3. If it is too slow, or to get granite-97m-r2's quality at bge-micro's cost: distil granite-97m-r2 into a 3 or 4 layer student with a French and English vocabulary (a few GPU hours), judged on these same sets.

## Adopted: granite-107m cut to French and English (2026-12-12)

`ia/embeddings/granite_fr_en.py --min-count 3` keeps the pieces seen at least 3 times in 60 000 articles of French and 60 000 of English Wikipedia (44 million pieces in all), every one-character piece below U+2E80 and the emoji, and the special pieces: 53 643 of 250 002. The weights stay in bfloat16; the files the app downloads are `model.safetensors` (62.9 MB) and `tokenizer.json` (2.0 MB), against 214 MB for the full model and 35 MB for bge-micro.

The measure sets, which the corpus did not include, are split exactly as by the full model for 85.5 % of their texts (the others have a rare word that gets another split), and the scores do not move:

| | Alloprof | Syntec | XPQA FR | XPQA FR→EN | XPQA EN→FR | SciFact |
|---|---|---|---|---|---|---|
| full | 0.18 / 0.32 | 0.63 / 0.79 | 0.50 / 0.54 | 0.26 / 0.31 | 0.44 / 0.51 | 0.47 / 0.57 |
| cut | 0.18 / 0.32 | 0.63 / 0.79 | 0.50 / 0.54 | 0.26 / 0.30 | 0.44 / 0.51 | 0.47 / 0.57 |

**In Dart** (`tool/benchmark/embed_speed.dart`, compiled ahead of time, one core of the same 2015 i5):

| | a line | a paragraph | 128 tokens |
|---|---|---|---|
| bge-micro | 38 ms | 145 ms | 243 ms |
| granite cut | 63 ms | 270 ms | 481 ms |

Twice the time, as twice the layers. Both spend it in the matrix products of `bert.dart`, about 15 times slower than PyTorch: the place to win time for both.

**Similarity.** granite's cosines sit lower: on Syntec and XPQA FR, unrelated pairs have a median of 0.55 (bge-micro 0.63) and relevant ones 0.71 (0.74). The least similarity of a match goes from 0.6 to 0.53, which lets through the same share of unrelated pairs.

Replaced on 2026-12-24 by granite-97m-r2, with its inner loops in C: [`docs/semantic/MODELS.md`](../semantic/MODELS.md).

## Bigger models (2026-12-13)

granite-embedding-278m-multilingual, multilingual-e5-base, bge-m3 and Qwen3-Embedding-0.6B were measured with the same script (`--models`), and their results added to `multilingual-models.json`. Qwen3 is the best (0.61 of mean nDCG@10 against 0.50 for granite-107m), but 40 times slower. The summary and the conclusion are in [`docs/semantic/MODELS.md`](../semantic/MODELS.md).
