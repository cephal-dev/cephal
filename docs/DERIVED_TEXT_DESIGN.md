# Derived text design

Status: decided with the user on 2026-12-19. This document says where the text that comes from an object is kept and shown:
- the transcript of a recording;
- the readable text of a web page;
- the text read in an image (added on 2026-12-22);
- the text of a PDF.

It amends one invariant of `docs/NESTING_DESIGN.md` (I4) and raises the sync protocol to 6.

## 1. The rule

**The text that comes from an object is the child of that object, and folds and unfolds with it.**

| Object | Its text | Shown by default |
|---|---|---|
| A recording (audio block) in a note | the transcript, one text block per paragraph, **children of the audio block** | yes, unfolded |
| A link (web bookmark) in a note | the page's readable text (FR-9.8), as blocks, **children of the link** | no, folded |
| An image in a note | the text read in it (FR-9.3), one text block per paragraph, **children of the image**, once the user asks for it | yes, unfolded |
| A PDF | the extracted text stays in the `extracted_text` property, for search only | not shown (decided on 2026-12-19) |
| A dictation (FR-9.7) | unchanged: the text is the parent and the audio its hidden child | the text |

A dictation and a voice note follow the same idea: the parent is what the user meant to put there, the child is its companion.

## 2. Outside a note

A link or a PDF of the home screen is not in a note by default (FR-4.3). The nesting design requires every text block to be in a note (I1): search, tags, tasks, queries, the semantic index and the sync repairs all walk up from a text block to its note. So **a link of the home screen holds no blocks**, and keeps no text.

- **The page's text is read when the link goes into a note of its own**, by "Create a note": its button on the tile, or the zone that shows while it is dragged. The page is fetched once:
  - its title names the note;
  - its text goes under the link, folded.
- **A link shared from another app** (FR-9.2, FR-9.8) makes the same note at once while "Keep the text of shared pages" is on, so that the text is there offline. With the setting off, it stays a link in the Inbox.
- **A link moved into an existing note** ("Into a note…", a drop on a note tile) arrives with no text. Its "Add the page text" row fetches it there.

A first version kept the page in a `page_text` property of the home link, searchable, read into blocks when the link entered a note. It was left out: a second home for the same text, to keep in the search index, the sync repairs and the exports, for little gain.

## 3. In the editor

- A block whose children are derived text shows a labeled row under it rather than the folding arrow alone, because the arrow is too small to be found on a phone:
  - "Transcript" for a recording;
  - "Image text" for an image;
  - "Page text" for a link.

  A tap folds or unfolds the text. The row counts the paragraphs when folded.
- **A link with no page text yet** shows "Add the page text" in the same place. A tap fetches the page (FR-9.8) and adds its text, unfolded this time, since the user asked for it.
- **A recording with no text yet** shows "Transcribe" in the same place (2026-12-22). The text is written in the background, the note open or not, and comes unfolded, except when the user is typing below: the line they are on must not move. A dictation is offered it only when its block is empty, and the text goes in that block.
- **An image in which text was read** shows "Add the image text" in the same place (2026-12-22). A tap puts it under the image, unfolded. Not by itself, unlike a transcript: many photos hold a few words nobody wants in the note. An image without text, or not read yet, shows nothing.
- The children are ordinary blocks: edited, searched, tagged, linked. Tab and Shift+Tab work under a recording or a link like under any block.
- Backspace at the start of the first child does not merge into the media block, as today for a block after a media block (FR-3.2).

## 4. Moving

- **On the home screen**, PDFs and links move like notes (FR-4.3):
  - a long press makes them draggable on a phone;
  - the breadcrumb, a folder and a note are drop targets;
  - "Create a note" is a drop zone while one is dragged, and a button on their tile. An image has the drop zone only: its tile stays without a button more.
- **In a note**, dragging a link, a PDF, an image or a file by its handle shows **Take out of the note** first in the panel of notes (`BlockDropOverlay`); the block's menu has the same entry, for touch screens. The block goes to the end of the note's folder, as an item of the home screen. What is nested under it **stays in the note, where it was**: delete and merge never drop children, and neither does this. The message offers an Undo.

  A recording stays in its note: the home screen has no tile for it.
- **Text blocks keep their drag handle** in the note. Whether they should still be dropped on another note is the user's open question (2026-12-19).

## 5. Sync

Nothing new travels between devices:
- `parent_id` already syncs, last change wins;
- the children's text syncs through the text CRDT, as any text block;
- `collapsed` syncs as a property.

What changes is a repair. After each batch, `SyncApplier._repairNesting` moves the children of a media block out of it (I4).

- **I4 becomes:** a PDF, a file or a table part is never a parent. **A recording, a link or, since 2026-12-22, an image may be, inside a note.** A link of the home screen still holds no blocks (I1).
- **Why the protocol changes:** a 0.6.3 device would keep "repairing" a transcript out of its recording, and send the repair back, so that no structure would last. The sync protocol goes from 5 to 6. Devices of different protocols refuse each other with the usual "different versions" message. Nothing is lost: they sync again once both are updated. Since protocol 7 such a change no longer stops sync between versions (`docs/SYNC_DESIGN.md` §7.7): images came with data level 8, and a 0.7.0 to 0.7.4 device that heard of it leaves their text under them, its editor too.

## 6. Existing data

- **Old voice notes**, whose transcript follows the audio as siblings, stay as they are: nothing tells a transcript from text written after it.
- **Old captured pages**, which are notes, stay notes.
- **Old links in a note** have no text until "Add the page text".

## 7. Markdown

- **Export:** the children of a recording or a link are written after it, indented as nested list items, as for any block with children (nesting design §7.1). The text is all there.
- **Import:** they are read back as list items. They nest under a link written as a list item; under a recording they come after it. The structure may be flatter than in the app, the text is kept.
