# Sync design (FR-12.1 to FR-12.7)

Status: **accepted**, 2026-11-25 (decisions in §13). Steps 1 (the text CRDT), 2 (clocks and recorder), 3 (the merge engine), 4 (the open editor), 5 (the transport), 6 (attachments) and 7 (background sync on mobile, not yet tried on devices) are done; the rest is not implemented yet.

This document fixes the data model, the merge rules, the migration and the protocol of the local peer-to-peer sync before any code is written. The spec puts the CRDT design first because it changes the data model (FR-12 design note); the transport comes after.

## 1. Goals and limits

- Two or more devices **of one user** keep the same workspace. No server and no account. Devices find each other on the local network (FR-12.1).
- Pairing is explicit, and all traffic is encrypted and authenticated (FR-12.2).
- Sync is incremental, runs in the background and never blocks the app. A device can stay offline for weeks (FR-12.3).
- Attachments follow their blocks (FR-12.4).
- Concurrent edits to the text of one block merge without loss or questions (FR-12.5).
- An edit beats a concurrent delete (FR-12.6).
- Each device shows when it last synced with each peer, and the last error (FR-12.7).

These are not goals: real-time co-editing with cursors, several users or permissions, sync over the internet (the self-hosted server, FR-12.8, comes later, but the protocol below works the same over any byte stream).

## 2. What syncs

| Data | Synced | How |
|---|---|---|
| `block`: parent, order, type | yes | last writer wins (LWW), per field group (§4.2) |
| `block_content.content` of text blocks | yes | text CRDT, one per block (§4.3) |
| `block_content.content` of a note block (its title) | no, it is derived | rebuilt from the first child after merging (§5.8) |
| `block_content.content` of media blocks (the attachment reference) | yes | LWW, it never changes after creation |
| `block_property`, user and app keys | yes, except `text_checked` | LWW per `(block_id, key)` (§4.4) |
| Deletions | yes | tombstones (§4.5) |
| Attachment files | yes | content transferred after the blocks, checked by SHA-256 (§7.6) |
| `links`, `block_tags`, `block_references`, FTS, embeddings | no | derived from the text, rebuilt locally after a merge |
| `extracted_text` (OCR, PDF text) | yes, since #191 (LWW like any property) | read once, by the first device that has the file; the others take it with the block and index it, so a desktop without Tesseract still finds a photo's words, a phone does not read a PDF again, and the text is searchable before its file arrives. A device reads a file only when no text came (`MediaIndexer.indexArrived`, `catchUp`); if two read it at once, the later write wins. Texts extracted before #191 are recorded once by `SyncRecorder` (`sync_meta` key `extracted_text_recorded`). The first design kept it local because ML Kit and Tesseract read differently; that mattered less than every device doing the work, or not being able to |
| `text_checked` (a file read with no text in it) | no | a device's own note, so it does not read the file at every start; another device may find text in it |
| Trash, version history | no | per device (spec §19, v1 answer). A remote deletion lands in the local trash |
| `shared_preferences` (language, theme, daily note format, reminder switch, semantic search on/off) | no | per device |

Reminders (FR-3.22) are derived from the due date in the text, so every device will remind. That matches "not synchronised in v1": no reminder state travels, but every device notifies. To revisit if it is annoying.

## 3. Identity and clocks

- Each database gets a **replica id** (a UUID v4) the first time sync is set up, stored in `sync_meta`. It is not the device's pairing key (§7.2): restoring a backup gives a new replica id (§8.3), and the key stays the same.
- Every local change gets a **hybrid logical clock** (HLC) stamp: wall time in milliseconds, a counter and the replica id, encoded as a fixed-width string that sorts lexicographically, `<millis 13 digits>-<counter 4 hex>-<replica>`. The HLC never goes backwards. It moves past any stamp received from a peer, so a device with a late clock cannot lose all its writes. Stamps are compared as strings: the replica id breaks ties, so the order is total.
- Each device keeps a **version vector**: for each replica it knows, the highest stamp of that replica it has fully applied (`sync_vv`). Because a replica's stamps only grow, one stamp per replica is enough.

LWW uses the HLC, so "last" means the last change by the clock, close to what the user expects. Version vectors decide what to send (§7.4) and whether a delete was concurrent with an edit (§5.2).

## 4. Data model

### 4.1 Principle

The live tables stay as they are. The editor, search, export and every other feature keep reading `block` and `block_content.content` as today. Sync adds **side tables**: stamps, CRDT states and tombstones. One recorder (§6) updates them inside the same transaction as the write it describes. Migrations stay additive.

### 4.2 Block structure: LWW registers

A block has three independent registers, each with its own stamp:

- **position:** `(parent_id, order)` together. A move changes both, and merging them separately could put a block at another parent's order.
- **type:** paragraph, heading, to-do, done…
- **existence:** handled by tombstones (§4.5).

`created_at` never changes. `updated_at` becomes local metadata: it is set to the time of the stamp that last changed the block.

Two devices that insert at the same place can pick the same fractional `order`. The display then sorts by `(order, id)`, which is the same on every device.

### 4.3 Block text: a sequence CRDT per block

Each text block has a CRDT state (`block_text.state`) next to its plain text. `block_content.content` stays the materialized text and the source of truth for the rest of the app. The CRDT is only used to merge.

**Why one CRDT per block:** the spec scopes the CRDT to the text of each block (FR-12.6). Blocks are short, so states are small, a block can be sent alone, and a block deleted with its note takes its history with it.

**Algorithm: Fugue**, our own implementation (`client/lib/sync/fugue_text.dart`), chosen in the spike of step 1 (`docs/benchmarks/crdt-spike.md`). [`yjs_dart`](https://pub.dev/packages/yjs_dart) 1.1.15 was the other candidate: plain Yjs documents in the port did not converge, and loading a state that has the device's own client id crashes.

- One node per code point. A character is a right child of the one just before it if that one has none, otherwise a left child of the one that follows. The text is the in-order walk, siblings sorted by id `(replica, seq)`, `seq` counting the replica's characters in that block. Text typed in one go is a chain, so two devices typing at the same place give two pieces of text one after the other, never mixed letters.
- **Encoding:** a chain of consecutive ids is one run, with its deleted ranges and the UTF-8 of its live characters. A UUID replica id takes 16 bytes. Equal states encode to equal bytes.
- **Text that existed before sync** (§8.2) gets ids that depend only on the text: replica `#` + the first 8 bytes of its SHA-256. Two devices that start from the same text (sample content, a daily note, §5.6) therefore have the same nodes, and the merge does not double the text. `FugueText.initialState` writes that state without building a tree.

The interface:

```dart
abstract class TextCrdt {
  String get replica;
  String get text;
  void edit(String after);         // diff against text → inserts / deletes
  void merge(Uint8List remote);    // idempotent, commutative; FormatException on a bad state
  Uint8List encode();
}
```

The stamps of a block's text live in `block_clock.text_stamp` (§8.1), not in the CRDT state.

**From the editor to the CRDT:** the editor keeps writing plain text. At save time the recorder knows the text before and after for each block. A diff in code points (`client/lib/sync/text_diff.dart`: common prefix and suffix, then Myers on the middle, capped at 400 edits) turns that into inserts and deletes, applied at the right places of the current state. A local edit therefore stays a small operation even when a remote change arrived in the meantime (§5.7).

**Tombstones inside the text:** deleted runs are kept as long as a known peer may still refer to them. A run deleted at stamp S can be dropped once every paired device's version vector covers S. With a handful of devices that happens after one sync round. A device that has not been seen for 90 days is no longer waited for; when it comes back, its blocks are merged by a full state exchange (§7.4).

### 4.4 Properties: LWW per (block, key)

`block_property` rows have a random `id` today, so two devices setting `pinned` on the same note would create two rows. For sync, a property is identified by `(block_id, key)`. It gets a stamp, and a removal is a tombstone value (`NULL` with a stamp). The merge enforces one row per `(block_id, key)`. `aliases` (a JSON list) stays one LWW value: two concurrent alias edits keep only the last one, which is acceptable for a rare action.

### 4.5 Deletions: tombstones

The trash removes a subtree from the live tables (FR-2.13), and the editor deletes rows for removed blocks. Sync needs to remember both:

- `sync_tombstone(block_id, stamp, seen)`: one row per deleted block. `seen` is the deleting device's version vector at the time of the delete, which §5.2 needs to tell whether an edit was concurrent.
- A restore from the trash re-creates the blocks with their ids and a newer stamp. A newer existence stamp wins, so a restored note comes back on the other devices too.
- **A deleted block keeps what was known of it** (changed in step 3): its `block_clock` row stays, marked `dead`, with its text state and its properties. A tombstone is sent with that state, and the receiver keeps it too. The reason: a tombstone's `seen` makes the receiver's version vector cover the block's stamps, so the receiver must have their values. Without them, a block brought back by a device that knew less (an older position, say) would win, and the newer value would be lost everywhere: the convergence test found exactly that. A block that comes back (trash, undo, a refused delete) goes on from that state, so its text is not doubled either.
- Tombstones and the state they keep are erased after every paired device has seen them and 90 days have passed (not done yet).

## 5. Merge rules

### 5.1 LWW registers

For position, type, attachment reference and properties, the value with the larger stamp wins. Equal stamps are impossible, because the replica id is in the stamp.

### 5.2 An edit beats a concurrent delete (FR-12.6)

A delete D (stamp, `seen`) arrives for block B. B has a change C (a text, position, type or property stamp).

- If C is covered by `seen`, the deleting device knew C when it deleted. The delete applies.
- Otherwise C is concurrent, and the delete is **refused** for B.

The unit is the **note**, because a note that comes back with only its edited paragraph would be worse than either outcome:

- A note deleted on A while one of its blocks was edited on B comes back **whole** on A (out of A's trash, with the edit), and stays on B.
- A folder deleted while one of its notes was edited: the folder chain down to that note is kept, and the other notes of the folder are deleted. A folder that only lost children still exists, empty or not.
- A paragraph deleted on A while it was edited on B comes back in A's note.

The device that refuses a delete writes a new existence stamp for the kept blocks (`max_stamp` moves, the registers keep theirs), so every device ends up with the same answer. A device that brings a block back because a record beats its tombstone does the same: another device may hold a merged tombstone that covers the record but not this new stamp.

A **zero stamp** (§8.2) is not an edit: a block that existed before sync and was never touched since is known to any delete. So the sample content deleted on one device stays deleted when a device that also had it syncs.

The rule is checked against every stamp of the block (position, type, content, existence) and of its properties.

### 5.3 Orphans

A block can arrive whose parent is deleted and not refused by §5.2, for example a note moved into a folder that another device deleted. Moving into a folder or creating a block in a note counts as an edit of that block. §5.2 then keeps the folder chain, so no block is left without a parent. If a parent is missing for any other reason (an old peer, a bug), the block waits: its parent may come later in the session. After a session, `SyncApplier.repairOrphans` moves what is left to the Inbox: a note or folder directly, the blocks of a missing note into a note of their own (fixed id from the missing parent, so two devices make the same one). The problem is to be logged in the sync status (step 8).

### 5.4 Cycles

A moved into B on one device, B moved into A on another, gives a cycle after merging. After applying a batch, the merge looks for cycles among the moved folders. In each cycle, the block whose position stamp is the **largest** is moved to the root (the first draft said "to its old place", which the merged state no longer knows). The fix depends only on the merged state, so every device computes the same fix. Each writes it with its own stamp, but the values are the same, so LWW converges.

### 5.5 Unique titles (FR-2.6)

Two devices can create "Courses" offline. After merging, the note whose creation stamp is larger is renamed "Courses (2)" (then "(3)"…). The creation stamp is the note block's type stamp: a note's type never changes. **Only the device that made the later note renames it** (the replica of that stamp): the rename is an edit of the heading's text, and two devices making it would merge into "Courses (2) (2)". Until that device syncs, the two notes share the title. A note recorded before sync has a zero stamp of the device that turned sync on; after a backup restore that device has a new replica id, so such a note is never renamed by the merge (the user can). It does not rewrite links: `[[Courses]]` keeps pointing at the first note. Aliases share the same namespace (FR-6.8), so the same rule should apply to an alias that collides with a title: not done yet.

### 5.6 Special notes and folders

- **Inbox, Journal, Templates** (`system` property): each device creates its own. On the first sync two `system = inbox` folders exist. The merge keeps the one with the smaller id, moves the children of the other into it and deletes the other. From the first sync onward, ids are agreed, and a new device creates these folders with a **deterministic id** (UUID v5 of `cephal:system:inbox`…), so the merge rarely needs to fold them.
- **Daily note** (FR-4.11): two devices can create the note of the same day offline. The daily note gets a deterministic id from its day (UUID v5 of `cephal:daily:2026-11-25`), so both create the same block: its children are merged by order, and nothing is duplicated. The title format is a per-device setting, so the title is plain LWW.
- **"Getting started"** (`sample_content.dart`): a new device creates it on its empty database. With deterministic ids (per language: an English and a French sample are two folders, not one text mixing both), the copies are the same blocks, and the sample is not doubled on the device that already had it. On a device that deleted it, it stays deleted: its blocks have zero stamps, which no delete has to know (§5.2).
- Done in step 3: `IdFactory.named` / `IdFactory.system` (UUID v5 of `cephal:<name>`) for the three system folders, the daily note and its first blocks (template blocks too, by their order), and the sample content. `BlockDatabase.freeId` takes a random id instead when the fixed one is in the trash, so a restore does not collide. Folding duplicates keeps the folder with the fixed id when there is one, else the smaller id.

### 5.7 An open note receives a remote change

The editor keeps the note in memory and saves it as a whole on navigation (`_persistNote`). With sync, the save must stop writing "the note as I hold it" and instead write "what I changed in this session":

- the text diff of each block whose text changed since it was loaded;
- the position of each block that moved, the type of each block whose type changed;
- the deletions of the blocks removed in this session.

Blocks that the session did not touch are not written, so a remote change to them is not overwritten. When a remote change concerns the open note, the editor gets an event (as with `refactoring_events.dart`) and rebuilds the blocks by id (like `_restore` for undo). The undo history is not merged: after a remote change, undo only goes back to that point.

Done in step 4 (`editor.dart`, `RichTextEditorState.applyRemote`, `sync/text_merge.dart`, `utils/block_orders.dart`):

- **The baseline.** The editor keeps each block as it was last loaded or saved. A save writes the blocks that differ from it, the new ones and the deletions, and the note block only the first time or when its title changed. Since the note block is not rewritten, a move of the note made elsewhere stays. The tags and references of the blocks written are indexed again; the links of every block are, as before.
- **Orders.** A move or an insert changes the order of as few blocks as possible: the longest increasing run keeps its orders. Before, every block was renumbered, so every move rewrote all of them.
- **On `SyncEvents` for the note,** the editor loads it and merges it in memory, in the save queue:
  - a block not touched here takes the new version;
  - a block changed only here keeps its text;
  - a block changed on both sides gets a three-way merge of its text, with the CRDT;
  - a block new there is added;
  - a block deleted there goes, unless it was changed here;
  - a block deleted here stays deleted, unless it was changed there.
  The merge itself is synchronous once the note is loaded, so nothing typed is lost.
- **The caret.** The focused block is rebuilt at once (the first draft waited for a 2 s pause), and the caret keeps its place relative to the change.
- **A note deleted elsewhere** closes when nothing was typed here. Otherwise the next save writes it again, and it comes back everywhere (§5.2).

### 5.8 Titles and links

- A note's title is `block_content.content` of the note block, copied from its first child at each save. After a merge, it is recomputed from the merged first child. The note block itself never gets a CRDT.
- A rename rewrites `[[Old]]` in other notes (FR-5.5). The rewritten blocks are ordinary text changes, and they sync like any other. A `[[Old]]` typed on another device at the same time stays dangling after the merge. To catch it, a rename is kept for 90 days in `sync_rename(note_id, old_title, stamp)`. After a merge, any unresolved link that matches a recent old title is rewritten to the current title, as one more local change.

### 5.9 Text merges and their stamps

A text block has one content stamp, and a peer that covers that stamp is taken to have the state that goes with it. Two states merged give their union. If the union equals one of them, it keeps that one's stamp; if it is a third state, the merging device gives it a new stamp. Otherwise a third device that had either stamp would never get the other half (the convergence test found that too).

### 5.10 Derived data after a merge

After applying a batch: links, tags, references and FTS are rebuilt for the blocks whose text changed (the same code as a save). The semantic index is updated in the background. Reminders are planned again (`TaskReminders.requestResync()`). The home list is refreshed if it shows a touched folder.

## 6. Recording local changes

Done in step 2 (`client/lib/sync/sync_recorder.dart`, `sync_schema.dart`). **Changed from the first draft:** the draft routed every write site through a recorder and forbade other writes by a test. Instead, **SQLite triggers** on `block`, `block_content` and `block_property` note every write, whoever makes it, in the write's own transaction. A trigger writes the id of the block (and the key of a property) into `sync_dirty` / `sync_dirty_property`, with the time of the write. No write site had to change, and a write added later is caught too. While sync is off (no `replica_id` in `sync_meta`), the triggers write nothing.

`SyncRecorder.flush` then compares each noted block with what was last recorded and stamps only what changed:

- **What it compares:** `block_clock` holds the recorded parent, order, type, and the content of plain-value blocks. `block_text` holds the CRDT state of text blocks.
- **A save that changes nothing gets no stamp,** even though today it upserts every block of the note.
- **The stamp of a change** is the HLC moved to the time of the write, not of the flush. So a flush can wait, for example until before a sync session. Step 3 must flush before applying remote changes, or a local write made earlier would be stamped after them.
- **A deleted block** becomes a tombstone with the version vector it was deleted under.
- **A block that comes back** from the trash, or from a refactoring undo, gets a newer existence stamp than its tombstone.
- **A block created and deleted between two flushes** leaves nothing.
- **The first text of a new block** gets the same text-derived ids as text that existed before sync (§4.3). Two devices that create the same block with the same text (deterministic ids, §5.6) therefore do not double it.
- **Content kinds:** text blocks go through the CRDT. Folders, images, PDFs and bookmarks are a plain value, last writer wins, so a concurrent folder rename keeps one name rather than both. A note's own content (its title) is not synced (§5.8).
- **Properties** are one per `(block_id, key)`; the most recent row wins locally. `text_checked` is not synced (§2).

`SyncRecorder.mismatches` lists every difference between the live tables and what was recorded. The tests run the real services (trash, refactoring, tags, tasks, import, sample content) and check that it is empty after a flush.

`BackupService.restore` (FR-11.4) replaces the whole database: see §8.3, done by `SyncRecorder.afterRestore`.

## 7. Protocol

### 7.1 Discovery

mDNS / DNS-SD, service `_cephal._tcp`, through [`bonsoir`](https://pub.dev/packages/bonsoir) (Android, iOS, macOS, Windows, Linux). The TXT record carries the device id and a protocol version, never the user's name or notes. The UDP broadcast of the `local-p2p-sync` branch is replaced: broadcast is often filtered, and iOS restricts it.

Platform setup: Android needs a multicast lock and network permissions. iOS needs `NSLocalNetworkUsageDescription` and `NSBonjourServices`. macOS needs the network client and server entitlements.

Done in step 5 (`lib/sync/net/discovery.dart`): the service is named `cephal-<device id>`, its TXT record holds `id`, `os` and `v`. The addresses of every resolution of a device are kept together. Avahi often gives only a link-local IPv6 address with no interface: it is tried on every interface that has one, all candidates at once, IPv4 first, and the first connection wins.

Finding a paired device again (2026-12-19, #236). The announcement alone was not enough: after the computer's app restarted, an iPhone and the computer each showed the other as "not on this network" until the app was quit on the iPhone. What a device does now, with nothing for the user to set:

- **A stable port.** A device listens on the first free port of a pool of five, `26430` to `26434` (`SyncService.portPool`), below the ephemeral ranges of Linux, Android, Windows and Apple systems; on a port the system picks when all five are taken. After a restart it is back on the same port, so what another device has in its mDNS cache stays right.
- **The listening socket opened again.** iOS takes back the listening socket of an app in the background (Apple's TN2277). A phone back from the background closes it, opens it again on the same port and announces itself again; so does the service when the socket closes by itself.
- **Addresses remembered.** After each session, a device keeps where it reached the other: the address of the connection, the announced addresses and the port it listens on, at most six addresses, in `sync_meta` (`peer_addr:<id>`, `lib/sync/net/peer_addresses.dart`), on this device only. A session is tried at the announced address and port, at the remembered addresses, and on the pool's ports, all at once. A socket that connects may be another program, or another Cephal of the same computer: the Noise `KK` handshake, which only the paired device completes, is tried on each in turn; only a refusal at the announced address counts as the device's own. A paired device not found is tried at its remembered addresses every 30 s, the delay doubled at each failure up to 5 min; reached that way, it is shown on the network.
- **The search started again.** A device found that does not answer is taken off the network (#189), and the search starts again after 5 s, the delay doubled up to 5 min: what a phone resolves first may come from its cache. "Sync now" also looks again for a paired device not found, this device announced anew. Every 10 s the device's addresses are compared: another Wi-Fi or a new address starts the search and the announcement again, and tries the absent devices at once.
- **Either side starts the session.** The device with the smaller id starts when it sees the other. The other starts it itself when none came within 4 s: only one direction may pass (a firewall that refuses connections to the computer, an iPhone whose socket iOS took back). When both start at once and refuse each other (`busy`), the one with the smaller id tries again after 0.5 s, the other after 4 s if nothing came meanwhile.
- **A device that leaves is let go** (#263). Once a write failed, or 2 s after the other side closed the connection, sending fails, and closing a channel takes 3 s at most: Dart's own socket may otherwise wait for ever, and the device was then "busy" until the app was quit. A device that answers "busy" is asked again after a delay that doubles, up to 5 minutes.

What no local sync can do: reach a device on another network, or on a Wi-Fi that keeps its devices apart (a guest network). The devices page then shows the device as not on this network.

### 7.2 Keys and pairing (FR-12.2)

- Each device generates a long-term **X25519 key pair** on first use. The private key is kept in the platform's secure storage. Its public key is the device's identity.
- **Pairing**, on both devices at once: one shows "Pair a device", the other picks it from the list of devices found. They run a Noise `XX` handshake. Both screens then show a **6-digit code** derived from the handshake hash. The user checks the codes match and confirms on both devices. A man in the middle would have a one-in-a-million chance of producing the same code. This works between two computers, with no camera.
- A **QR code** (address, public key, one-time secret) can be added later on phones. It skips the comparison.
- After pairing, each device stores the other's public key and name in `sync_peer`. Later sessions use Noise `KK` with the known keys, and an unknown key is refused.
- "Forget this device" deletes the row. The other device is then refused.

Done in step 5 (`noise.dart`, `secure_channel.dart`, `device_identity.dart`): `Noise_XX_25519_ChaChaPoly_SHA256` and `Noise_KK_25519_ChaChaPoly_SHA256` of our own over `cryptography`, checked against the cacophony test vectors (since 2026-12-25, ChaCha20-Poly1305 and the hash of the files are in Rust, `client/rust/`: a connection carries about 50 MB/s instead of 4, `docs/benchmarks/native-and-queries.md`). Before the handshake the device that connects sends a preamble in the clear, `CPHL`, the version and the mode (pair or sync), and for a sync its public key, so that the other finds it in `sync_peer`; the preamble is the Noise prologue, so changing it breaks the handshake. The device id is the first 8 bytes of the SHA-256 of the public key, in hex, and is `sync_peer.peer_id`. Pairing is accepted only while the pairing screen ("Devices and sync") is open; each side sends its name and platform inside the handshake, the code is 6 digits of a SHA-256 of the handshake hash, and each side sends its answer encrypted. The private key goes to `flutter_secure_storage`; where it fails (a Linux desktop with no keyring) to a file next to the database that only the user can read.

### 7.3 Transport

TCP, one connection per pair of devices. Messages are length-prefixed frames encrypted with ChaCha20-Poly1305 after the handshake (Noise transport). The primitives come from [`cryptography`](https://pub.dev/packages/cryptography). Messages are encoded in CBOR or a small hand-written binary format; they are not JSON, because the CRDT states are binary.

Done in step 5: a frame is a 2-byte length and a Noise message of at most 64 KB; a session message is cut in as many frames as it needs, the first byte of each plaintext saying whether it is the last. The messages (`wire.dart`) are `hello`, `changes`, `done`, `error` and the pairing answer, in a hand-written format: varints, strings with their length, 8-byte doubles for orders.

### 7.4 A sync session

1. `hello`: protocol version, replica id, version vector.
2. Each side sends what the other lacks: every row with a stamp not covered by the other's vector (any register of a block, not just its largest stamp: a block's largest stamp may be covered while an older one from a third device is not). A block goes with all its properties, and a tombstone with the block's last state (§4.5). That covers structure registers, properties, tombstones, and the CRDT state of each block whose text has a stamp the other lacks. The whole state of a block is sent (blocks are small), and merging is idempotent.
3. Rows are sent in batches of about 500, in stamp order per replica. The receiver applies a batch in **one transaction** in a background isolate (FR-15.5), then advances its vector for that replica. An interrupted session resumes where it stopped, and a batch is never half applied.
4. `done`: both sides store the session time and the other's vector in `sync_peer` (FR-12.7).

Done in step 5 (`sync_session.dart`, `sync_service.dart`): both sides send at once. Only the last batch carries the sender's vector, so the receiver advances its own once it has everything; an interrupted session leaves the batches applied whole, and the next one sends again what is still not covered (merging is idempotent, so the result is the same; it is not resumed where it stopped). After a session, orphans are repaired (§5.3). When a paired device appears, the one with the smaller device id starts a session, so that they do not both start; a connection while a session with that device runs gets `busy`. The batches are applied on the main isolate for now; on desktop sqflite already runs the database in its own isolate.

Until protocol 6, the protocol version went up whenever a merge or repair rule changed, since two devices that repair the same data differently would undo each other's repairs: 3 with nested blocks, 4 with the lists of to-dos (FR-3.32), 5 with tables (FR-3.24), 6 when a recording or a link in a note started to hold the text that comes from it (`docs/DERIVED_TEXT_DESIGN.md`, 2026-12-19). Devices of different versions refused each other with a message that said to update. Since protocol 7, devices of different versions sync: §7.7.

When a peer is behind the garbage collection of §4.3 (unseen for over 90 days, or a new device), the session sends a **snapshot** of the whole workspace instead, and the receiver merges it like ordinary batches.

**When sessions run:** at start-up, when a paired device appears on the network, then every 30 seconds after a local change (debounced) while a peer is reachable. They also run from a "Sync now" button.

**In the background on mobile** (decided on 2026-11-25: to try in v1):

- **Android:** a periodic WorkManager task (at least every 15 minutes, on an unmetered network) looks for paired peers and runs one session. Android may space the runs out further when the battery is low.
- **iOS:** a `BGAppRefreshTask`, which iOS runs when it chooses, often a few times a day, for about 30 seconds. A session that does not finish resumes at the next run (§7.4, step 3). Running mDNS in the background still has to be checked on a device; a known peer can also be tried directly at its last address.
- Either way, a sync only happens when another device is awake on the same network. A phone in a pocket often meets a computer that is asleep, so the foreground sync stays the main path.
- The background task uses the same `SyncApplier`. Since it runs with no editor open, it does not depend on §5.7.

Done in step 7 (`lib/sync/background_sync.dart`, `workmanager` 0.10): one periodic task, `fr.cephal.cephal.sync`, at least 15 minutes apart on an unmetered network on Android, a `BGAppRefreshTask` asked for no sooner than 15 minutes on iOS (`AppDelegate.swift`, `Info.plist`: `BGTaskSchedulerPermittedIdentifiers`, `UIBackgroundModes` `fetch`). It is scheduled while a device is paired and cancelled when none is left. A run has 25 seconds on iOS and 2 minutes on Android. If the app is alive in the same process, the run asks the app's own service to sync through a port (`IsolateNameServer`), so that two services never run at once. Otherwise it starts a service of its own, has one session with each paired device it finds, and stops. The device with the smaller id starts a session, as in the foreground. The other waits 3 seconds for it, because the other device may still hold it as seen and not start, then starts itself, and a `busy` is tried again up to 3 times. The device key is readable after the first unlock (Keychain `first_unlock_this_device`), so a locked phone can sync. A run never makes a key, and on a phone a secure storage that fails is an error, never "no key yet", so that a paired key is never replaced. Trying a known peer at its last address without mDNS is not done.

### 7.5 Applying remote changes

Applying a batch is a single entry point, `SyncApplier.apply(batch)`, which:

- follows the rules of §5;
- writes the live tables through the same database classes, marking the changes as remote, so they get no new stamp;
- rebuilds the derived data (§5.10);
- sends one event with the ids of the notes touched.

### 7.6 Attachments (FR-12.4)

References are already unique and immutable (`attachments/<uuid>/<name>`). A media block's register carries the reference, the file size and its SHA-256. After the blocks, the receiver asks for the files it lacks, in 256 KB chunks, resumable, written to a temporary file and moved into place once the hash matches. Until then, the image or PDF block shows a "waiting for sync" placeholder. A file whose block is deleted is not requested.

Done in step 6 (`lib/sync/attachment_files.dart`, `sync_session.dart`, protocol 2): the size and hash do not travel with the block's register but in the answer to a request, so the block format is unchanged. After the changes both ways, each device asks for the files of its live image and PDF blocks that are not on disk, one at a time: `fileGet` (reference, offset), answered by `fileHeader` (size and SHA-256, or "not here") and 256 KB `fileChunk`s, then `filesDone`. One device asks while the other answers, then the other way round, the one with the smaller replica id first. A file arrives in `<db dir>/.sync_partial/<SHA-256 of the reference>`, outside `attachments/` so that no backup or export takes it, is resumed from its length at the next session (a reference names one content for ever), and is moved into place once size and hash match; otherwise it is deleted and asked for again next time. The sender computes the hash once and keeps it in `attachment_meta`, so §8.2 needs no hashing pass. A device sends only a safe reference (`attachments/<id>/<name>`, no `..`) used by a live block or the trash, and writes only a safe one. A file the other device lacks too is asked for again at the next session. Image and PDF blocks, in the editor and on the home screen, show "Waiting for sync" while sync runs and the file is not here (`components/attachment_presence.dart`), and the file when it arrives (`AttachmentStore.arrived`). A transfer cut by a broken connection fails the session, as for the changes.

### 7.7 Devices on different versions (FR-12.9)

Until protocol 6, every new block type or repair rule raised the protocol, and two devices of different versions refused each other until both were updated. Phones update through the stores, rarely on the same day as a computer, so sync stopped for days at each release. Since protocol 7 (2026-12-19), devices of different versions sync, and the protocol only changes for a new message format.

**Two numbers instead of one.**

- The **wire protocol** (`SyncSession.protocol`, 7) is the format of the messages. `hello` says the newest and the oldest format a device speaks (`Hello.protocol`, `Hello.oldest`), and the session uses the newest both speak; devices refuse each other only when they share none. A later version that needs a new format keeps speaking the older ones. `hello` stays readable by every version: its fields after the version vector travel as entries of the vector whose key starts with `~` (never a replica id), which an older reader keeps out of the vector and otherwise ignores. Protocol 6 and older read a `hello` of 7 as "protocol 7" and say to update: that is the last time every device must be updated together.
- The **data level** (`SyncModel.level`, 7 in 0.7.0, 8 since images hold their text, 9 since the vault) is what the app knows of the data: its block types, their rules, its internal properties. It goes up with each such change instead of the protocol. Devices of different levels sync.

**What makes it safe.**

1. **The data model is open.** A block's type is a string, a property is a key and a value, a block's content is a text (a CRDT) or a value. A later feature stores its data only in these, never in a new column, table or message field, so an older device keeps everything it receives and sends it on, to a third device too, unchanged.
2. **The content kind travels with the block.** Each block record of `changes` carries its kind (`ContentKind`: text, value, none). A device that does not know a type keeps the kind it learned (`sync_meta`, key `kind:<type>`), so its recorder and its merge treat the block as its sender does. A type's kind never changes, and a type's name is never given to another type.
3. **Unknown types are kept as they are.** `BlockType.unknown` stands for any type the app does not know. The real name stays in the database (`Block.rawType`) and every write uses it (`Block.typeName`): the trash, versions, backups, templates and refactorings keep it. An unknown block is not indexed (search, tags, links, references), since its text may not mean what it seems, and Markdown export leaves it out (`cephal.json` keeps it).
4. **A note that holds an unknown block opens read-only**, with a banner that says it holds something made by a newer version of Cephal and to update the app to edit it. The rest of the note is shown, the unknown block as a card. An older editor therefore never rearranges what it does not understand. A note open in the editor that receives one saves what was typed, then turns read-only. On the home screen, an item of an unknown type is a plain tile that can be moved and deleted.
5. **Repairs belong to the newest version.** Each device keeps the highest data level it has heard of and when (`sync_meta`, `model_seen`), sends it in `hello`, and takes the highest it receives, so that the news crosses a device that never met the newest one. While a level above its own was heard of in the last 30 days, a device skips the repairs that depend on what a type means: children of media blocks, recordings and links (I4), and tables (`_repairTables`). It keeps those that do not: cycles, orphans, titles, system folders. The newest device makes the skipped repairs, and they come back as ordinary changes. Once every device is up to date, every device repairs again; a newer device that is never seen again stops counting after 30 days.
6. **Internal properties of later versions start with `_`.** Every key starting with `_` is internal: left out of the property panel, the property filters, queries, boards and the calendar, and refused as the name of a user's property. The internal keys from before this rule (`system`, `collapsed`, `todo_view`, …) stay as they are.
7. **Catching up after an update.** The app keeps the list of the block types it knew at its last start (`sync_meta`, `known_types`). When an update knows more, the blocks of the new types get their search entries, tags, links and references at start-up (`SyncCompat.catchUp`). The files of a new attachment type arrive at the next sync, since the files a device asks for are those of the types it knows.
8. **The user is told.** While a newer version was heard of, the "Devices and sync" page says that a device runs a newer version of Cephal and to update this one to see everything.

**What a later feature must do.** Raise `SyncModel.level`, not the protocol. Keep its data in block types, properties (internal keys start with `_`) and content. When an older editor would break it by ordinary editing (rearranging, merging, normalizing blocks), give it a block type of its own, so that its notes are read-only on older devices. A repair rule that depends on types needs nothing more: older devices skip such repairs while it exists. Raise the wire protocol only for a new message format, and keep speaking the older one.

## 8. Migration

### 8.1 Schema version 13

Additive, created by the migration to version 13, empty until sync is turned on:

```sql
CREATE TABLE sync_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);            -- replica_id, hlc
CREATE TABLE sync_vv (replica TEXT PRIMARY KEY, stamp TEXT NOT NULL);
CREATE TABLE block_clock (            -- no foreign key: it outlives the block until the flush
  block_id TEXT PRIMARY KEY, parent_id TEXT, ord DOUBLE NOT NULL, type TEXT NOT NULL,
  value TEXT,                          -- content of plain-value blocks (folder, image, PDF, bookmark)
  position_stamp TEXT NOT NULL, type_stamp TEXT NOT NULL,
  content_stamp TEXT NOT NULL, max_stamp TEXT NOT NULL,
  dead INTEGER NOT NULL DEFAULT 0,     -- version 14: deleted, kept with its tombstone (§4.5)
  created_at INTEGER NOT NULL DEFAULT 0);  -- version 14: of the block, the earliest of two copies
CREATE INDEX idx_block_clock_max ON block_clock(max_stamp);
CREATE TABLE block_text (block_id TEXT PRIMARY KEY, state BLOB NOT NULL);
CREATE TABLE property_clock (
  block_id TEXT NOT NULL, key TEXT NOT NULL, value TEXT, stamp TEXT NOT NULL,  -- NULL value: removed
  PRIMARY KEY (block_id, key));
CREATE TABLE sync_tombstone (block_id TEXT PRIMARY KEY, stamp TEXT NOT NULL, seen TEXT NOT NULL);
CREATE TABLE sync_rename (note_id TEXT NOT NULL, old_title TEXT NOT NULL, stamp TEXT NOT NULL);
CREATE TABLE sync_peer (
  peer_id TEXT PRIMARY KEY, name TEXT NOT NULL, public_key BLOB NOT NULL,
  vv TEXT, last_sync INTEGER, last_error TEXT);
CREATE TABLE attachment_meta (reference TEXT PRIMARY KEY, size INTEGER NOT NULL, sha256 TEXT NOT NULL);
CREATE TABLE sync_dirty (block_id TEXT PRIMARY KEY, at INTEGER NOT NULL);          -- filled by triggers (§6)
CREATE TABLE sync_dirty_property (block_id TEXT NOT NULL, key TEXT NOT NULL, at INTEGER NOT NULL,
  PRIMARY KEY (block_id, key));
```

`docs/FORMATS.md` gains these tables. `cephal.json` and the Markdown export do not, because they describe the content, not the sync state.

### 8.2 Turning sync on for an existing workspace

The first time sync is enabled (`SyncRecorder.enable`):

- each block gets a `block_clock` row with stamp `0-0000-<replica>`: older than any real change, so a peer's later edit wins over an untouched block;
- each text block gets a CRDT state made of one run with its current text;
- each property gets a `property_clock` row;
- each attachment gets its size and hash;
- the system folders keep their random ids, and §5.6 folds duplicates at the first sync.

For the 50 000 notes of the benchmark (296 062 blocks, `test/benchmark/sync_recorder_benchmark_test.dart`), this takes 31.6 s on a 2015 laptop: the clocks in one SQL statement, the CRDT states built in a background isolate 5 000 at a time. Attachment hashes are computed when a file is first sent (step 6, §7.6).

**The first pairing of two existing workspaces** merges them. Notes with the same title fall under §5.5, and nothing is deleted. The pairing screen says so, with the number of notes on each side.

### 8.3 Backup restore

A restore (FR-11.4) brings back an older database, with stamps from its time. If it kept its replica id, its counters could be reused and peers would ignore its new changes. So after a restore:

- the device takes a **new replica id**;
- it forgets its version vector, so its next session is a snapshot exchange (§7.4);
- the restored content is merged with the peers like a second workspace. Notes deleted since the backup come back only on the restored device, as with any merge.

Restoring a backup on one device does not erase the other devices. The restore dialog should say so.

## 9. Effect on other features

- **Trash (FR-2.13):** deleting writes tombstones. Restoring writes newer existence stamps. Purging after 30 days changes nothing for sync. A remote delete puts the subtree in the local trash with the place "deleted on <device>".
- **Version history (FR-2.14):** not synced. A merge that changes a note takes a version first, with the reason `before-sync`, throttled like a save, so a bad merge can be undone from the history.
- **Undo (FR-3.6):** local to the open editor (§5.7).
- **Refactoring (FR-10.x):** blocks keep their ids, so a move is a position change and a split or merge is position, text and delete changes. The undo of a refactoring is itself a set of ordinary changes.
- **Import, templates, capture:** creations, nothing special.
- **Search index (FR-7.7):** rebuilt per block after a merge.

## 10. Performance

- **Initial sync of a large workspace:** text plus CRDT overhead. Yjs-style run encoding of text typed in order adds a few bytes per run, so 50 000 notes of a few kilobytes should take tens of megabytes plus attachments. That is a few seconds of transfer on a local network. Applying it is the cost to measure, in batches in an isolate.
- **Background session (mobile):** within iOS's 30 seconds, a normal session fits; a snapshot does not and resumes over several runs.
- **Normal session:** a few blocks. The cost is the `hello`, then one indexed query per replica on `block_clock.max_stamp`.
- **Save:** one extra diff and CRDT update per changed block. A paragraph is short, so this costs well under a millisecond.

## 11. Implementation steps

Each step is one PR, with tests, and leaves the app working with sync off.

1. ~~**Spike:** `yjs_dart` against our own Fugue behind `TextCrdt`. Convergence property tests (random edits on 3 simulated replicas, random delivery order, then equal text), state size and speed on the 50k benchmark. Choose.~~ Done on 2026-11-26: Fugue (`docs/benchmarks/crdt-spike.md`).
2. ~~**Clocks and recorder:** HLC, replica id, schema 13, `SyncRecorder` at every write site, the test that forbids other writes, enabling sync on an existing workspace (§8.2).~~ Done on 2026-11-26, with triggers instead of write sites (§6).
3. ~~**Merge engine without a network:** `SyncApplier` and the rules of §5, tested with replicas in memory (two databases in one test). This is where most of the risk is: edit against delete, cycles, titles, system folders, daily notes, an open editor.~~ Done on 2026-11-26 (`sync_applier.dart`, `sync_changes.dart`, schema 14). The open editor is step 4: `SyncEvents` tells it. Left for later: alias collisions (§5.5), `sync_rename` (§5.8), tombstone garbage collection.
4. ~~**Editor writes its session diff** (§5.7) and reloads on remote changes.~~ Done on 2026-11-26 (`test/sync/editor_sync_test.dart`).
5. ~~**Transport:** mDNS, Noise handshake, pairing screen with the 6-digit code, sessions and batches. Tested between two processes on one machine, then two devices.~~ Done on 2026-11-26 (`lib/sync/net/`, `test/sync/noise_test.dart`, `session_test.dart`, `sync_service_test.dart`), tried between two processes on one Linux machine with real mDNS (`tool/sync_peer/main.dart`). Two devices are still to try.
6. ~~**Attachments** (§7.6).~~ Done on 2026-11-26 (`lib/sync/attachment_files.dart`, `test/sync/attachment_sync_test.dart`), tried between two processes with real mDNS.
7. ~~**Background sync on mobile** (§7.4): WorkManager and `BGAppRefreshTask`, checked on devices.~~ Done on 2026-11-27 (`lib/sync/background_sync.dart`, `test/sync/background_sync_test.dart`); **not yet checked on devices**.
8. ~~**Status and settings:** list of paired devices, last sync, last error, "Sync now", "Forget" (FR-12.7). Sample content and the spec updated.~~ Done on 2026-11-30: the list came with step 5; step 8 added the status of the home screen (`components/sync_status.dart`), renaming this device (for the next pairings) and a paired one (on this side), and a sample note section.

The `local-p2p-sync` branch (TCP server, UDP broadcast) is a sketch that step 5 replaces. It can be deleted once this document is accepted.

## 12. Tests

- **Convergence:** property tests with N simulated replicas, random operations (text edits, moves, type changes, deletes, restores, properties, renames), random delivery order and duplicates. Then every replica has the same live tables, no block is lost unless it was deleted with no concurrent edit, and no cycle exists.
- **Named scenarios**, one per rule of §5.
- **Interrupted sessions:** cut after any batch, resume, check the result is the same.
- **Real devices:** Linux with Android, then macOS with iOS, on the user's own network.

## 13. Decisions

Answered by the user on 2026-11-25:

1. **Two existing workspaces at the first pairing:** they are merged (§8.2).
2. **Mobile in the background:** to try in v1 (§7.4).
3. **Reminders on every device:** acceptable for v1 (§2).
