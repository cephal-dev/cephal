<!-- Step 1 of docs/SYNC_DESIGN.md §11, 2026-11-26. Numbers from
     client/test/benchmark/text_crdt_benchmark_test.dart on the 50 000 notes
     of 50k-notes.md. Intel i5-6200U (2015, 4 threads), Linux,
     `flutter test` (JIT). -->

# Text CRDT spike: our Fugue against `yjs_dart`

**Decision: our own Fugue** (`client/lib/sync/fugue_text.dart`), behind `TextCrdt` (`client/lib/sync/text_crdt.dart`).

## Correctness

Both candidates went through the same tests (`client/test/sync/text_crdt_test.dart`):

- the convergence property test: 3 replicas, random edits (accents, emoji, line breaks), states sent at random, delivered in any order, sometimes twice;
- named cases: two devices typing at the same place, an insert inside text deleted elsewhere, a local edit after a merge, merge idempotent and commutative, the same text before sync on two devices, a bad state.

| | Fugue | `yjs_dart` 1.1.15 |
|---|---|---|
| Convergence, 300 seeds in CI | passes | fails at seed 0 |
| Convergence, 20 000 seeds | passes | not run |
| Named cases | all pass | 5 fail |

`yjs_dart` fails without our adapter too. Two plain Yjs documents with one concurrent insert each at the same place end with different texts (`aXYZ123b` and `abXYZ123b`). Loading a document that already has items of its own client id crashes: `Doc.clientID` is final in the port, and the Yjs code it copies assigns it. Yjs also needs a fresh client id for every session that loads a state, so each session would add a client to every block it edits. The port is not usable for us, and the dev dependency was removed after the spike.

## Cost of Fugue

On 245 984 text blocks (29.3 MB of UTF-8):

- **Turning sync on for an existing workspace** (sync design §8.2): 8.6 s for every block. The state is built without a tree (`FugueText.initialState`). The states take 34.2 MB, 116 % of the text, about 20 bytes more per block. The target was under a minute for 500 000 blocks.
- **A full snapshot** (decode every state, build its tree, encode it): 23.4 s. When the receiver does not have a block yet, it could store the state after checking it, without building the tree. That is to do in step 5 if snapshots are slow on phones.
- **Editing**, 2 000 blocks on two devices, 30 edits each per device, merging every 5 edits: 141 µs per edit (a save of a changed block), 341 µs per merge, encode included. After 60 edits per block, the states are 351 % of the text, and 35 % of the nodes are tombstones.
- **A long block** of 10 000 characters: 9.4 ms per edit. The cost grows with the length of the block (a walk of the tree and a diff), not with the size of the edit. Blocks are paragraphs, so this is a rare case.

## What is left for later steps

- **Garbage collection of tombstones** (§4.3) is not done. Deleted characters keep their id and parent, but not the character. A deletion costs 2 or 3 bytes in the encoding and does not cut runs.
- **The text is in code points.** A hunk never cuts a surrogate pair. A grapheme made of several code points (an emoji with a skin tone, a flag) can still be cut by two concurrent edits.
- **The diff** is Myers on the part between the common prefix and suffix, capped at 400 edits; a larger change is one replacement.
