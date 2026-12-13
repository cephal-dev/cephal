# How notes are cut before they are embedded

A model reads at most 128 tokens at a time in the app, and gives one vector for what it read. How a note is cut into those texts matters as much as the model: a short text with no context, or a long one cut off, is found badly by even the best model.

This page records today's cut, the known strategies, what was measured, and the cut proposed. Script: `ia/embeddings/chunking_bench.py`. Raw numbers: [`docs/benchmarks/chunking.json`](../benchmarks/chunking.json).

## 1. Today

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

`chunking_bench.py` reads public sets with long documents as notes. The document title is the note's title, and each sentence is a block (for Syntec, each line, then each sentence). The model is granite-107m as in the app, with texts cut at 128 tokens and 300 queries per set. A note is relevant if its document is.

| Variant | What is embedded |
|---|---|
| `doc128` | The whole document as one block: today, for a PDF or a long paragraph |
| `blocks` | One vector per block, the title a block of its own: **today, for a note** |
| `blocks+title` | Each block with "Title › " in front; the title is still a block |
| `chunk128` | Consecutive blocks packed up to 128 tokens; the title is the first block |
| `chunk128+ov` | The same, each chunk starting again with up to 20 % of the one before |
| `chunk128+ov+title` | The same, with "Title › " in front of each chunk and no title block |
| `chunk256+ov+title` | The same at 256 tokens (the model reads 256) |
| `late128` | Late chunking with today's granite, the chunks of `chunk128` |

### 5.1 Public sets (nDCG@10, note ranked by its best chunk; "blend" in brackets)

| Variant | Syntec (100 queries) | Alloprof | SciFact |
|---|---|---|---|
| `doc128` | 0.789 | *running* | *running* |
| `blocks` (today) | 0.748 (0.784) | | |
| `blocks+title` | **0.830** (0.835) | | |
| `chunk128` | 0.796 (0.809) | | |
| `chunk128+ov` | 0.772 (0.782) | | |
| `chunk128+ov+title` | 0.799 (0.821) | | |
| `chunk256+ov+title` | 0.816 (0.815) | | |
| `late128` (untrained) | 0.559 (0.568) | | |

On Syntec the shortlist by mean ("app") gave the same as max: with 90 notes, every note is in it.

### 5.2 Real notes

Four shopping queries on the developer's own notes (about 20 notes, read on the PC only; the expected note is a dictated shopping list). The place of the expected note:

| Variant | Places |
|---|---|
| `blocks` (today) | 5, 6, 3, 5 |
| `blocks+title` | 12, 12, 5, 4 |
| `chunk128` | 12, 11, 4, 3 |
| `chunk128+ov` | 11, 11, 5, 3 |
| **`chunk128+ov+title`** | **2, 1, 1, 1** |
| `chunk256+ov+title` | 2, 1, 1, 1 |
| `late128` (untrained) | 2, 2, 4, 4 |

### 5.3 Reading so far

- **The title in context helps everywhere it was measured.** Without it, packing blocks or adding overlap does not help, and sometimes hurts.
- **On real notes, the full combination wins clearly.** Chunks, overlap and the title in front put the expected note first, mostly because the short title blocks and the sample notes no longer stand alone. Four queries are not a measure, though: a test set of about 50 queries on the user's notes, kept on the PC, is still to write.
- **On Syntec**, `blocks+title` is best. The differences between the chunk variants (±0.02 on 100 queries) are within noise.
- **Late chunking with today's granite fails** on Syntec (0.56), as expected from a model that pools its first token. It is kept for the distillation.

## 6. Proposed cut

To confirm on Alloprof, SciFact and a private test set first.

1. **Units.** The blocks of the note in document order, without their markup. A block longer than the chunk is split at sentence ends into windows that overlap by 20 %.
2. **Chunks.** Consecutive units are packed up to 128 tokens (256 if the timings on phones allow it). A heading always starts a new chunk, and a block stays with its children (FR-3.28) when they fit.
3. **Overlap.** A chunk starts again with the last units of the one before, up to 20 % of its size.
4. **Context.** "Title › Heading › " is put in front of each chunk. The title is no longer a block of its own.
5. **Ranking.** The best chunk, among the notes shortlisted by their mean, as today. The blend with the mean is to decide on the private set.
6. **Storage.** A table `chunk_embedding`: chunk id, note id, first and last block, hash of the text, scale, vector. It replaces `block_embedding`, by an additive migration and a full reindex. Each result shows the block of the chunk closest to the query.
7. **Media.** The extracted text of a PDF or an image is cut the same way, as its own units, with "Title › file name › " in front.
