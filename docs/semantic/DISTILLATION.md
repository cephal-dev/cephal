# A small, very good embedding model: distillation spec

Status: proposed, 2026-12-13. Not started.

> **Since 2026-12-24 the app uses granite-97m-r2** ([MODELS.md](MODELS.md)), which already has most of the gain this page aims at (0.55 against 0.50), with its inner loops in C. Before starting, write this page again with that model as the student: the "no new Dart code" argument for granite-107m no longer holds.

## 1. Why

Semantic search (FR-7.8) uses granite-embedding-107m-multilingual, with its vocabulary cut to French and English (`ModelStore.modelName` `granite-107m-fr-en-1`, `docs/benchmarks/multilingual-models.md`). It is the best model for its cost that we measured. It is still weak on short French queries: a search for "liste de course" puts the user's shopping voice note fifth.

Bigger models do much better on the same public sets (nDCG@10, texts cut at 128 tokens, 300 queries per set, measured on 2026-12-13):

| Model | Parameters | Alloprof | Syntec | XPQA FR | FR→EN | EN→FR | SciFact | Mean | ms/block (PyTorch, 1 thread) |
|---|---|---|---|---|---|---|---|---|---|
| granite-107m (the app) | 107 M | 0.32 | 0.79 | 0.54 | 0.31 | 0.51 | 0.57 | **0.50** | 56 |
| granite-97m-multilingual-r2 (ModernBERT) | 97 M | 0.36 | 0.77 | 0.66 | 0.33 | 0.55 | 0.65 | 0.55 | 129 |
| granite-278m-multilingual | 278 M | 0.36 | 0.79 | 0.59 | 0.34 | 0.55 | 0.59 | 0.54 | 367 |
| multilingual-e5-base | 278 M | 0.32 | 0.78 | 0.61 | 0.24 | 0.54 | 0.64 | 0.52 | 378 |
| bge-m3 | 568 M | 0.39 | 0.82 | 0.71 | 0.42 | 0.61 | 0.56 | 0.59 | 1 886 |
| Qwen3-Embedding-0.6B | 596 M | **0.48** | 0.82 | 0.71 | 0.41 | 0.59 | **0.67** | **0.61** | 2 261 |

The timings were taken while the machine was busy: they give orders of magnitude only.

Qwen3-Embedding-0.6B is 21 % better than granite-107m, but 40 times slower and 6 times bigger. It is also a decoder, so the app would need new Dart code (`bert.dart` runs encoders only) or a native library. It cannot run on a phone over thousands of blocks.

**Goal:** teach granite-107m to rank as Qwen3 does. The model keeps its size, its speed and its architecture. The app only downloads new weights: no Dart code changes.

## 2. Scope

In scope:

- Fine-tune **granite-107m-fr-en** (the student) on French and English retrieval, with Qwen3-Embedding (the teacher) giving the scores.
- Use only public data, plus synthetic data generated from it.
- Measure on public sets the training never saw, and on a private set of the user's own notes that never leaves the PC.
- Ship the new weights through `ModelStore`, as a new model name.

Out of scope here (possible later steps, §9):

- a smaller student (3 or 4 layers) for slow phones;
- Qwen3 itself as an optional desktop model;
- changes to how notes are cut into blocks or scored.

## 3. Constraints

- **Privacy.** The user's notes never take part in training and never leave the PC. The private set (§6.2) is read on the PC only, its file is not committed, and nothing from it goes to a GPU rented online.
- **Licences.** The weights are published. The teacher, the student, the LLM that writes synthetic data, and every dataset must have a licence that allows distributing a model trained on them. The model card lists them all.
  - Teacher and student: Qwen3-Embedding and granite-embedding are both Apache 2.0.
  - MS MARCO and its translation mMARCO are non-commercial: leave them out.
  - Check each dataset's licence before using it, and write it down in the data manifest (§4.4).
- **Same architecture.** The student keeps `BertConfig.graniteFrEn`: 6 layers, 384 dimensions, 12 heads, positions from 2, first-token pooling. It also keeps the cut tokenizer (53 643 pieces) and no query prefix. `bert.dart` and the tokenizer stay as they are. `SemanticIndex` changes only for the way notes are cut (§5.2), and for late chunking if it is adopted (§5.3): `bert.dart` already has mean pooling (`Pooling.mean`, from bge-micro).
- **Same speed.** Same architecture, so the same time per block: 481 ms for 128 tokens in Dart on the 2015 i5. This must be checked, not assumed.
- **Where the code lives.** The training code goes in a private repository, as model training already does (`cephal-dev/cephal-transcript-refiner`). This repository gets this spec, the measures and the changes in the app.
- **Rented GPU.** Only public data goes there. The hourly price is stated before anything is created; tokens and keys are entered by the user.

## 4. Training data

### 4.1 Passages

Mostly French, also English, close to what personal notes contain:

- Wikipedia FR and EN (CC BY-SA): paragraphs cut at 128 tokens.
- The *train* splits of the public retrieval sets whose licence allows it (Alloprof, XPQA, to check). Never their *test* queries (§6.1).
- **Synthetic notes** written by an open LLM (Apache 2.0 or similar, run on the GPU), because public corpora do not look like notes:
  - shopping lists, to-do lists, short meeting notes;
  - a line of a journal, the title of a note alone;
  - voice-note transcripts with the mistakes of automatic transcription;
  - notes mixing French and English.

Target: about 1 million passages, 60 % French, 30 % English, 10 % mixed.

Passages are cut the way the app will cut notes (§5.2): the same chunk size and the note's title in front. Wikipedia articles give the structure: the article title is the note title, and a section title is a heading.

### 4.2 Queries

For each passage, an LLM writes one to three queries a person would type to find it:

- a few keywords ("liste de course", "rdv dentiste");
- a question ("quand est-ce que j'ai vu le plombier ?");
- a paraphrase with no word in common with the passage;
- a query in the other language (for cross-language search).

Queries the teacher does not rank in its top 5 for their own passage are dropped: they are badly written.

### 4.3 Hard negatives

For each query, the teacher ranks every passage. From its places 10 to 100, keep 20 passages: they are close to the query but are not the answer.

A passage the teacher scores almost as high as the positive (at least 95 % of its score) is probably a second right answer. It is dropped, not used as a negative.

### 4.4 Manifest and checks

- A manifest lists each source with its version, licence, size and share.
- Exact and near duplicates are removed.
- **Leakage check:** no training passage or query may share a long run of words with a test query or passage of §6.1. The check also covers 8-word overlaps.

## 5. Training

### 5.1 Student, teacher and losses

- **Student:** start from granite-107m-fr-en (the weights the app downloads today), in bfloat16.
- **Teacher:** Qwen3-Embedding-0.6B, with its retrieval instruction on queries. Qwen3-Embedding-4B (Apache 2.0) is a stronger teacher if the measures show the 0.6B one is the limit. It only runs on the GPU, once, to compute scores.
- **Loss:** the sum of two terms.
  - Contrastive (InfoNCE): the positive against in-batch passages and the hard negatives, temperature around 0.05.
  - Score distillation: KL divergence between the student's and the teacher's softmax over the positive and its negatives. Margin-MSE is the alternative to compare.
- **Settings to start from:**
  - learning rate 2e-5, warm-up 5 %;
  - batch of 256 queries (with gradient caching if memory runs short);
  - 1 to 3 epochs, texts cut at 128 tokens as in the app.
- **Ablations, one at a time:**
  - with or without the token embedding table frozen (20.6 M of its parameters; frozen, rare pieces cannot drift);
  - with or without the distillation term;
  - with or without the synthetic notes;
  - Qwen3 0.6B or 4B as the teacher.
- **Checkpoints:** every half epoch, each one measured on §6.1. The best checkpoint on the *validation* queries is kept, never the best on the test queries.

### 5.2 How notes are cut, chosen before training

The student is trained on texts cut as the app cuts notes. The strategies, the measures and the cut proposed are in [CHUNKING.md](CHUNKING.md). That cut is chosen first, with today's model, by `ia/embeddings/chunking_bench.py` (step 0). The script reads public sets with long documents as notes (a title, then one block per sentence), and the user's notes on the PC only. It compared:

- one vector per block, as today;
- consecutive blocks packed up to 128 or 256 tokens;
- an overlap between consecutive chunks (the last blocks of one start the next, up to 20 % of it);
- the note's title in front of each chunk ("Title › text"), instead of the title as a block of its own;
- the note ranked by its best chunk, as today, or by its best chunk blended with its mean.

Measured on 2026-12-13: blocks packed up to 128 tokens, with the title in front and no overlap (`chunk128+title`). Overlap never helped. Whether to blend with the mean is decided on the private test set.

The chosen cut must keep indexing incremental. A heading starts a new chunk, so that a block inserted at the top of a long note moves chunk boundaries only up to the next heading, and does not make every vector of the note change.

### 5.3 Late chunking

In late chunking, the whole note goes through the model once, up to 512 tokens (longer notes in windows of 510 tokens). Each chunk's vector is then the mean of the output vectors of its own tokens. Each chunk has thus "read" the rest of the note (its title, the blocks before it) without a prefix or an overlap.

granite-107m is trained for first-token pooling, not for the mean of a span, so late chunking does not work well with it as it is. Measured untrained, on Syntec it gets 0.56 of nDCG@10, against 0.79 for whole documents. On the user's shopping queries it already ranks the expected note 1st to 4th, against 3rd to 8th today. Training can teach it:

- **Two poolings.** The first token stays the pooling of queries and of `SemanticIndex.search`'s query. The mean over a span is learned for chunks read in their note. Mean pooling for queries too is an ablation.
- **Training texts.** Notes of several blocks (synthetic notes, Wikipedia sections), cut into chunks as in §5.2, each chunk with the queries written for it (§4.2).
- **Losses**, added to those of §5:
  - the contrastive and distillation terms, with the chunk's late vector as the passage;
  - a teacher target per chunk: Qwen3's vector of the chunk with its context ("Title › Section › chunk"), learned by cosine distance;
  - consistency: the student's late vector of a chunk close to its own first-token vector of "Title › chunk". The two poolings then agree, and the index can mix them during a migration.
- **Acceptance.** Late chunking replaces the cut of §5.2 only if it beats it on both:
  - at least +0.02 of nDCG@10 on the long-document sets (Alloprof, SciFact);
  - no loss on the private set.
- **What the app would change:**
  - `bert.dart` returns one vector per token span (the mean pooling exists);
  - `SemanticIndex` embeds a note by windows of 510 tokens, and a change in a block embeds its window again, not only its chunk. A save therefore costs up to one window (about 1 s on the 2015 i5 in Dart);
  - the vectors are stored per chunk, as with §5.2.

## 6. Evaluation

### 6.1 Public sets

These are the six sets of `ia/embeddings/multilingual_bench.py`. Each set's queries are split once, with a fixed seed, into **validation** (to choose checkpoints) and **test** (to report). The lists of query ids are committed.

The test queries and their passages are never trained on. One French set the training did not touch at all is added as a check of generalisation; MIRACL FR is a candidate, licence to check.

Every result is measured twice:

- in float32;
- through the app's int8 path (`Vectors.quantize`, then the dot product).

### 6.2 The user's notes (private)

- About 50 queries the user writes, each with the note or notes that should come first. They are kept in a file outside the repository.
- A script on the PC reads the app's database read-only, embeds with the candidate model, and reports where the expected notes come. It ranks notes the way the app does (`SemanticIndex.search`: best block per note).
- Nothing from this set is used for training or for choosing settings. It is only a final check.

### 6.3 Acceptance

A new model ships only if all of these hold:

- mean nDCG@10 on the six test splits is **at least 0.03 above** granite-107m (0.50), and no set loses more than 0.01;
- English (SciFact) does not fall by more than 0.01;
- on the user's notes, the mean rank of the expected note improves, and no query loses more than two places;
- the scores through the int8 path stay within 0.005 of float32;
- the vectors computed in Dart match PyTorch (cosine above 0.99999 on the reference texts, as `test/semantic_granite_test.dart` checks for the current model, its fixture `granite_reference.json.gz` made again);
- Dart time per block is unchanged (`tool/benchmark/embed_speed.dart`).

## 7. Shipping in the app

- **Weights:** published on the model's Hugging Face page as a new commit, with a model card giving the teacher, the data, the licences and the measures. The file names stay the same (`model.safetensors`, `tokenizer.json`).
- **`ModelStore`:** a new `modelName` (`granite-107m-fr-en-2`), the new commit, sizes and SHA-256. The old folder is retired, and the semantic index is rebuilt in full, as on any model change.
- **Threshold:** the least similarity of a match (`SemanticIndex.defaultMinSimilarity`, 0.53 today) is calibrated again. It is set so that the same share of unrelated pairs gets through, measured as was done for granite.
- **Docs:**
  - FR-7.8 in `FUNCTIONNAL_SPECIFICATION.md`;
  - `TODO.md`;
  - `CLAUDE.md` (semantic section);
  - a measures page in `docs/benchmarks/`.
- **Tests:** the Dart vs PyTorch reference vectors (`test/fixtures/granite_reference.json.gz`) are regenerated. The existing semantic tests run with the new model (`CEPHAL_MODEL_DIR`).

## 8. Steps

| # | Step | Where | Output |
|---|---|---|---|
| 0 | Baseline: the validation/test split, the int8 measure, the private-set script; granite-107m measured on all of them. The cut of notes chosen (§5.2) and shipped on its own if it is better | PC | lists of query ids, baseline numbers, the cut |
| 1 | Data: passages, synthetic notes, queries, filtering, leakage check, manifest | rented GPU | dataset + manifest |
| 2 | Teacher: embeddings of every passage and query, hard negatives, scores | rented GPU | scores |
| 3 | Training and ablations, then late chunking (§5.3) | rented GPU | checkpoints, measures |
| 4 | Evaluation: public test splits, int8, private set, Dart parity and speed | PC | measures page |
| 5 | Shipping: weights, `ModelStore`, threshold, docs | PC + Hugging Face | pull request |

Rough GPU cost: an hour or two for the LLM writing queries and notes, under an hour for the teacher scores with the 0.6B model, a few hours of training per run. That makes 5 to 15 GPU hours for the whole study. The exact price is given before renting.

## 9. Later

- **A 3 or 4 layer student,** for slow phones: start from granite-107m-fr-en with every other layer kept, and distil from the step 3 model or from Qwen3 directly. This needs `BertConfig` with fewer layers, no new code.
- **Qwen3-Embedding as an optional desktop model** ("more precise search"): new Dart code for a decoder, or llama.cpp (MIT). Vectors are not synced, so each device computes its own.
- **granite-97m-r2 as the student:** already 0.55 without training (§1), but a ModernBERT (rotary positions, GeGLU, local and global attention), so new Dart code and 2.3 times the time per block. Worth it only if the granite-107m student stays below 0.55.

## 10. Risks

- **Overfitting the measures:** controlled by the validation/test split, the untouched French set and the private set.
- **Synthetic data unlike real notes:** the private set is the check.
- **Forgetting English or cross-language search:** the data mix and the acceptance thresholds guard against it.
- **A gain that stays small:** 11 M non-embedding parameters limit how much of the teacher the student can take. A realistic aim is 0.53 to 0.56 of mean nDCG@10, not 0.61. If step 3 gives less than +0.03, the work stops there and the measures are kept.
