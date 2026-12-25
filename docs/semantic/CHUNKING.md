# How notes are cut before they are embedded

A model reads at most 128 tokens at a time in the app, and gives one vector for what it read. How a note is cut into those texts matters as much as the model: a short text with no context, or a long one cut off, is found badly by even the best model.

This page records today's cut, the known strategies, what was measured, and the cut proposed. Script: `ia/embeddings/chunking_bench.py`. Raw numbers: [`docs/benchmarks/chunking.json`](../benchmarks/chunking.json).

## 1. Before 2026-12-13

The cut below was the app's until the passages of §6 shipped.

- **One vector per block**, for the text blocks only: paragraph, headings, list item, numbered item, quote, to-do (`SemanticIndex.textTypes`). Since PR #193, images, PDFs and files are embedded by their extracted text.
- **The text is read alone.** The note's title is a block of its own (heading 1), embedded like the others, and no block sees the title or the heading above it.
- **Markup is removed** (`SemanticText.prepare`): `[[links]]` keep their text, `((references))` go, `#tags` keep their words, `**` and the like go. A block with fewer than 3 letters or digits gets no vector.
- **The text is cut at 128 tokens** (`LocalEmbedder.maxTokens`), about 90 words of French. Whatever follows is not read.
- **The note's rank is its best block**, among the 50 to 200 notes whose mean vector is closest to the query (`SemanticIndex._matches`). "Related notes" compare the means.

## 2. What goes wrong

1. **Short blocks have no context.** In a list, "du lait, des œufs" does not say "shopping"; the title or the line before does, and the model never sees them together.
2. **Short, generic blocks win too often.** A title such as "Welcome to Cephal" is vaguely close to many queries, and a note's rank is its best block.
3. **Long texts are cut.** A long dictated paragraph, or the text of a PDF (one block), is read only up to its first 90 words.
4. **The mean dilutes long notes.** A note on ten subjects has a blurred mean and can miss the shortlist. This shows only with many notes.

## 3. Strategies

The usual strategies of retrieval-augmented generation (RAG), and what they mean for notes:

| Strategy | What it does | For Cephal |
|---|---|---|
| **Fixed windows** | Cut the text every N tokens, whatever its structure | Ignores blocks; a list item or a sentence is cut in two |
| **Packing by structure** (recursive splitting) | Keep the structure's units (blocks, sentences) whole, and pack consecutive ones up to N tokens; split a unit only when it is longer than N | The natural fit: notes are made of blocks |
| **Overlap** | Each chunk starts again with the end of the one before (often 10 to 20 %), so an idea across a boundary is in one chunk whole | Costs more vectors; measured below |
| **Context in front** ("contextual retrieval") | Put the document's title and section in front of each chunk. Anthropic's version writes a sentence of context with an LLM; the structural version uses the titles | Cheap: the title and headings are known |
| **Late chunking** (Jina, 2024) | The whole document goes through the model once; each chunk's vector is the mean of its own tokens' outputs, so each chunk has read the whole document | Needs a model trained for mean pooling of spans; granite pools its first token. Planned with the distillation ([DISTILLATION.md](DISTILLATION.md) §5.3) |
| **Semantic chunking** | Cut where the similarity of consecutive sentences drops | One more embedding per sentence; notes already have blocks and headings |
| **Small to big** (parent and child) | Search small chunks, return the larger unit | Already so: the app returns notes, and shows the best chunk |
| **Multi-vector** (ColBERT) | One vector per token, compared token by token | Far too much storage and time on a phone |

**Ranking a note from its chunks:**

- **max:** its best chunk;
- **mean:** the mean of its chunk vectors;
- **blend:** 0.7 × max + 0.3 × mean;
- **app:** the best chunk among the notes shortlisted by their mean.

## 4. Constraints of the app

- **Incremental.** A save embeds again only what changed. With chunks that span blocks, inserting a block early in a note shifts every later boundary unless something stops it. A **heading starts a new chunk**, so a change moves boundaries only up to the next heading; the chunk's hash says whether its text really changed.
- **Speed.** 128 tokens take 481 ms in Dart on one core of a 2015 i5, against 63 ms for a line, and phones were never timed. Fewer, longer texts cost about the same in all, but each save may now embed a whole chunk.
- **Explanation** (FR-7.12). A result shows its closest block. With chunks, it shows the chunk, or the block of the chunk closest to the query.
- **Storage.** int8 vectors, about 400 bytes each. Merging short blocks makes fewer vectors; overlap makes more.
- **The note's mean** is still needed for "Related notes" and for the shortlist at 50 000 notes.

## 5. Measures

`chunking_bench.py` reads public sets with long documents as notes. The document title is the note's title, and each sentence is a block (for Syntec, each line, then each sentence). The model is granite-107m, the app's at the time (granite-97m-r2 since 2026-12-24; the cuts were not measured again with it), with texts cut at 128 tokens and 300 queries per set. A note is relevant if its document is.

| Variant | What is embedded |
|---|---|
| `doc128` | The whole document as one block: today, for a PDF or a long paragraph |
| `blocks` | One vector per block, the title a block of its own: **today, for a note** |
| `blocks+title` | Each block with "Title › " in front; the title is still a block |
| `chunk128` | Consecutive blocks packed up to 128 tokens; the title is the first block |
| `chunk128+ov` | The same, each chunk starting again with up to 20 % of the one before |
| `chunk128+ov+title` | The same, with "Title › " in front of each chunk and no title block |
| `chunk128+title` | `chunk128` with "Title › " in front of each chunk and no title block: no overlap |
| `chunk256+ov+title`, `chunk256+title` | The same at 256 tokens (the model reads 256) |
| `late128` | Late chunking with today's granite, the chunks of `chunk128` |

### 5.1 Public sets (nDCG@10, note ranked by its best chunk; "blend" in brackets)

| Variant | Syntec (100 queries) | Alloprof (300) | SciFact (300) |
|---|---|---|---|
| `doc128` | 0.789 | 0.316 | 0.567 |
| `blocks` (today) | 0.748 (0.784) | 0.299 (0.359) | 0.626 (0.653) |
| `blocks+title` | **0.830** (0.835) | same as `blocks` | **0.665** (0.643) |
| `chunk128` | 0.796 (0.809) | 0.366 (0.399) | 0.651 (0.663) |
| `chunk128+ov` | 0.772 (0.782) | 0.359 (0.383) | 0.647 (0.655) |
| `chunk128+ov+title` | 0.799 (0.821) | same as `chunk128+ov` | 0.663 (0.662) |
| **`chunk128+title`** | 0.805 (0.826) | same as `chunk128` | **0.666** (0.662) |
| `chunk256+ov+title` | 0.816 (0.815) | **0.384** (0.422) | 0.649 (0.648) |
| `chunk256+title` | 0.808 (0.797) | 0.370 (0.404), no title | 0.638 (0.638) |
| `late128` (untrained) | 0.559 (0.568) | 0.305 (0.323) | 0.541 (0.539) |

- **Alloprof's documents have no title** in the MTEB set, so the `+title` variants equal the ones without. Its documents are long (28 blocks on average, 2 556 notes), the case closest to a large workspace.
- **The shortlist by mean ("app")** gave the same as max on Syntec (90 notes, every note is in it), and within 0.01 of max on Alloprof and SciFact.

### 5.2 Real notes

Four shopping queries on the developer's own notes (about 20 notes, read on the PC only; the expected note is a dictated shopping list). The place of the expected note:

| Variant | Places |
|---|---|
| `blocks` (today) | 5, 6, 3, 5 |
| `blocks+title` | 12, 12, 5, 4 |
| `chunk128` | 12, 11, 4, 3 |
| `chunk128+ov` | 11, 11, 5, 3 |
| `chunk128+ov+title` | 2, 1, 1, 1 |
| **`chunk128+title`** | **2, 1, 1, 1** |
| `chunk256+ov+title` | 2, 1, 1, 1 |
| `chunk256+title` | 1, 1, 1, 1 |
| `late128` (untrained) | 2, 2, 4, 4 |

### 5.3 Reading

- **Packing blocks into chunks helps on every set**: +0.05 on Syntec, +0.07 on Alloprof and +0.025 on SciFact over today's one vector per block, with about half as many vectors. The gain is largest on Alloprof, whose documents are long: the case of a large workspace.
- **The title in front helps wherever there is one**: on Syntec, SciFact and the real notes. On the real notes it is what puts the expected note first: the short title blocks and the sample notes no longer stand alone.
- **Overlap never helped.** Against the same cut without it, it loses 0.004 to 0.024 on the three sets, and changes little on the real notes. It also makes more vectors. It is left out.
- **`blocks+title` is best on Syntec** (0.830 against 0.805), but it cannot help long documents (Alloprof: 0.299 against 0.366 for chunks) and keeps twice as many vectors. Differences of ±0.02 on 100 queries are within noise.
- **256 tokens against 128** brings nothing measurable, even on long documents: Alloprof 0.370 against 0.366 (without overlap or title), Syntec 0.808 against 0.805, SciFact 0.638 against 0.666; on the real notes 1, 1, 1, 1 against 2, 1, 1, 1. A long note is not lost at 128: it is cut into more chunks. Each save would embed twice as many tokens, and the passage shown under a result would be twice as long. 128 stays; the size is a setting in the code, to look at again with the private test set and the timings on phones.
- **Ranking by a blend with the mean** helps on Alloprof (+0.03 to +0.04) and Syntec, and changes little on SciFact. To decide on the private test set.
- **Late chunking with today's granite fails**: below packed chunks on every set (0.56 against 0.80 on Syntec, 0.31 against 0.37 on Alloprof, 0.54 against 0.65 on SciFact), as expected from a model that pools its first token. It is kept for the distillation.
- **Four queries on real notes are not a measure.** A test set of about 50 queries on the user's notes, kept on the PC, is still to write.

## 6. The cut (shipped)

`chunk128+title` in the measures above: the best or close to it on every set, and on the real notes. Adopted and shipped on 2026-12-13 (`lib/semantic/note_chunks.dart`, `SemanticIndex`). The blend with the mean and the size (128 or 256) are to check on a private test set, and everything is measured again once the transcript refiner cleans dictated notes.

1. **Units.** The blocks of the note in document order, without their markup. A block longer than the chunk is split at sentence ends.
2. **Chunks.** Consecutive units are packed up to 128 tokens (`NoteChunker.maxTokens`; 256 if the timings on phones and the private set say so). A heading always starts a new chunk. Children follow their block in document order, so they are packed with it when they fit.
3. **No overlap.** It was measured and never helped (§5.3).
4. **Context.** "Title › Heading › " is put in front of each chunk. The title is no longer a block of its own.
5. **Ranking.** The best chunk, among the notes shortlisted by their mean. The blend with the mean is to decide on the private set.
6. **Storage.** A table `chunk_embedding`: note id, place, the blocks it reads, hash of the text, scale, vector. It replaced `block_embedding` (schema version 15, then every vector computed again). A note is cut again after a save, or at a full check when the fingerprint of its blocks (`semantic_note`) changed; a chunk whose text did not change keeps its vector. Each result shows the block of the chunk that shares most words with the query, its first block when none does.
7. **Media.** The extracted text of a PDF or an image is cut the same way, as its own units, with "Title › file name › " in front.
