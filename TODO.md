# Cephal — TODO

Implementation status against `FUNCTIONNAL_SPECIFICATION.md`. Each item cites the requirement it implements (FR-x.y). Status was checked against the code on `main` (f38204d, after PR #62).

Legend: `[x]` done · `[~]` partial (details inline) · `[ ]` not started

Everything is in scope for v1 unless marked **Later**.

---

## 0. Suggested order

Done: foundations, backlinks and rename propagation, tags, shared content and OCR, the home tag filter, block references, refactoring tools (FR-10.x), i18n, Markdown import, the hybrid backup archive.

The remaining work, in the order decided on 2026-11-23 (safety first):

1. **Data safety**: ~~trash 30 days (FR-2.13)~~ (done), ~~automatic daily backup (FR-11.8)~~ (done except mobile share), ~~version history (FR-2.14)~~ (done), ~~the trash and history in the backup (FR-11.10)~~ (done)
2. **Tasks**: ~~to-do block (FR-3.20)~~ (done), ~~open-tasks view grouped by note (FR-3.21)~~ (done), due dates (done) and local reminders (FR-3.22, written, to check on devices)
3. **Comfort**: ~~find and replace in a note (FR-3.23)~~, ~~pinned items (FR-4.10)~~, ~~daily note (FR-4.11)~~, ~~aliases (FR-6.8) with the property panel (FR-2.9)~~, ~~templates (FR-6.7)~~, ~~searchable properties (FR-2.9)~~ (done)
4. ~~Finish export and import: an import action on mobile, exporting one note or folder, the format document (FR-11.2, FR-11.3, FR-11.7)~~ (done)
5. ~~Small editing items: inline styles (FR-3.13), drag a block to another note (FR-3.4), undo / redo (FR-3.6), sort (FR-4.7), keyboard shortcuts (FR-3.19)~~ (done, except indent, which waits for nested blocks)
6. **Graph views** (FR-8.x), drawn by the app: ~~local graph (FR-8.1, FR-8.3)~~ (done), ~~global graph (FR-8.2)~~ (done); list views (FR-8.4) **Later** (2026-11-25: backlinks, the tag page and search already cover them)
7. ~~**Semantic search** (FR-7.8 to 7.14) with bge-micro downloaded on first use~~ (done)
8. **Writing comfort, before sync** (decided on 2026-11-25): ~~inline styles (FR-3.26)~~ (done), outline and heading links (FR-4.13, FR-5.15), link preview (FR-5.16), focus mode and counts (FR-3.27), spell check (FR-3.25)
9. CRDT design (text of each block only, accepted in `docs/SYNC_DESIGN.md`), then P2P sync (FR-12.x)
10. **After sync:** two panes (FR-4.12), global capture (FR-9.9), external links (FR-4.14), any file (FR-9.12), rediscovery (FR-7.15 to FR-7.17), widget and scanner on mobile (FR-9.10, FR-9.11)
11. **Protection** (**Later**, postponed on 2026-11-25): app lock (FR-11.11), optional password-protected backup (FR-11.9, once the library question of spec 19 is answered)
12. Accessibility (FR-14.3) and performance hardening (FR-15.x), done alongside the others rather than last

---

## 1. Data model (spec 2)

- [x] FR-2.1/2.2 Block model: stable UUID, type, parent, fractional `order`, timestamps, separate content table
- [x] FR-2.3 Single parent per block
- [x] FR-2.4 Cycle detection when moving folders
- [x] FR-2.5 Cascade delete (confirmation not verified)
- [x] FR-2.8 Creation / modification dates stored
- [x] FR-11.6 Additive DB migrations (currently version 10; migrations are not reversible, so back up before testing on real data)
- [x] FR-2.6 Unique note titles (case-insensitive, trimmed): checked on save with an edit / "Title (2)" dialog; DB v5 migration renames existing duplicates. Rename UI and link rewriting are FR-5.5
- [ ] FR-2.8 UI to show creation / modification dates
- [x] FR-2.13 Trash: `TrashService` writes the deleted block and everything under it (blocks, text, properties, tags, outgoing references) as JSON into `trash_item` (DB v9) and removes the rows from the live tables, so search, backlinks, tags, links and exports need no change; the files of images and PDFs are kept through `trash_attachment` until the purge. Restore writes the rows back with the same ids and recomputes the links in both directions; a taken title becomes `Title (2)`; a missing folder means the root; a block whose note is gone goes into a new note `Restored blocks`. Items older than 30 days are erased at startup and when the trash page opens; the page (`components/trash_page.dart`, bin button in the home bar) restores, erases one, or empties. Deleting from the home list shows a snackbar with Undo. Trashed: notes, folders, home-level images, PDFs and bookmarks, and images / PDFs removed from a note. **Not trashed on purpose:** text blocks (they only vanish by merging or by being empty). Not done: no Undo snackbar when a PDF / image is removed inside a note (it is in the trash page); the trash is not in `cephal.json`, so a restore that falls back to it starts with an empty trash; tags, links and references pointing INTO a trashed note are recomputed from text on restore
- [x] FR-2.14 Version history (`NoteVersions`, DB v10 `note_version`, `components/version_history_page.dart`, clock button in the editor's bar): `snapshotIfDue` runs inside the editor's save transaction **before** the note is overwritten, so a version is the state before a change; forced at the first save of an editing session, then at most every 5 minutes, skipped when the text is the same as the last (FNV hash), gzipped JSON of the blocks (id, type, order, text); kept 30 days (purged at startup and when a version is taken) and at most 200 per note. The history page lists them, the comparison page shows changed / comes back / removed blocks (unchanged hidden behind a switch) and restores after a confirmation. `restore` takes a `before-restore` version first (so it can be undone by restoring that one), keeps the ids of blocks still there, puts back deleted ones (a new id if the id lives in another note now), takes out added ones (images and PDFs go to the trash), applies an older title as a rename (links follow, `(2)` if taken) and re-indexes tags, links and references; open editors reload through `RefactoringEvents`. Erasing a note from the trash erases its versions. **Not done:** a restore does not bring a purged attachment back; no diff inside a block (a changed block shows the old and the new text); the history is not in `cephal.json`; versions of a note merged away stay until they expire
- [x] FR-2.9 Custom properties: `block_property` (DB v7); the property panel of a note (`components/note_properties_sheet.dart`, sliders button of the editor) shows its aliases and its own key / value properties, added, edited and deleted at once; the keys the app uses (`BlockPropertyDatabase.internalKeys`: `system`, `extracted_text`, `pinned`, `daily`, `aliases`) are hidden and refused. Searchable: `key:value` / `key:"two words"` / `key:` in the home search bar become filter chips (`models/property_filter.dart`, `services/database/property_search.dart`, `SearchTokens.typingProperty` / `finishedProperty`), values suggested after the colon, combined with tags (AND), template notes and internal keys left out. **Not done:** no property on other blocks than notes, values are plain text (no types, dates or lists, no `<` / `>` comparisons), property values are not found by plain text search (only through a filter), no shortcut from the property panel to a filter
- [ ] FR-2.10 Source reference on media and notes (original URL / file name, import date)
- [x] FR-2.11 Attachments copied into app storage (`AttachmentStore`), blocks store a relative `attachments/<id>/<name>` reference; legacy absolute paths are migrated at startup
- [x] FR-2.12 Attachment deleted when its last block is deleted, from the home screen or from inside a note (the cross on an image / PDF, or an unsaved one added and removed)
- [x] Block types without UI: `quote` and `code` now have an editor UI; `numberedItem` was added to the enum (additive, no migration)
- [~] `BlockRepository`: parent/child queries are still a TODO (`block_repository.dart:71`)
- [ ] Remove or implement empty files: `models/workspace.dart`, `models/node.dart`, `components/draggable_block_tile.dart`

## 2. Editing (spec 3)

- [x] FR-3.1 Enter splits a block
- [x] FR-3.2 Backspace on empty block deletes it (protected blocks respected)
- [x] FR-3.3 Reorder blocks by drag-and-drop inside a note
- [x] FR-3.7 `# ` `## ` `### ` headings
- [x] FR-3.8 `- ` list item
- [x] FR-3.12 Bare URL becomes a web bookmark
- [x] FR-3.17 Atomic note save
- [x] Image, PDF (document) and bookmark blocks render
- [~] FR-3.5 Switch block type: the slash menu converts a block to any text type (paragraph, headings, bullets, numbered, quote, code); no drag-free way yet to convert an image / bookmark
- [x] FR-3.18 Save on back navigation and 2 s after the last keystroke (serialised save queue); a duplicate title is not autosaved
- [x] FR-3.4 Drag blocks between notes (`editor/widgets/block_drop_targets.dart`): dragging a block by its handle opens a panel of notes (at the right on wide windows, at the bottom on narrow ones): the notes linked to or from this one, then the ones changed last, then "Another note…" (the note picker with its search). Dropping on one moves the block there through `RefactoringService.moveBlocks`, with undo; dropping anywhere else reorders as before (`BlockDragController.consume` tells the list to skip its reorder). Not tried on a phone (long press, then drag)
- [x] FR-3.6 Undo / redo across blocks (`editor/note_history.dart`, `RichTextEditorState.undo` / `redo`): Ctrl/Cmd+Z, Ctrl/Cmd+Shift+Z and Ctrl+Y, taken before the text field's own undo, and undo / redo buttons in the editor bar (for phones). The history keeps the whole note (id, type, text of each block, and the caret) before each step; typing in one block is one step until a 1 s pause, another block or 5 s of typing; Enter, merge, delete, the cross on an image, reorder, paste, `/` menu, a type change (`# `, a to-do checked) and replace all are one step each. Blocks keep their ids, so references and links still hold. At most 200 steps, kept while the note is open. Files of images and PDFs taken out are only deleted when the editor closes, and an image a save had put in the trash leaves it when an undo brings it back. A renamed note's links are rewritten in the kept states too; a refactoring or a version restore starts the history again. **Not done:** the OCR / PDF text of an image brought back from the trash this way is lost until it is indexed again; the history is lost when the note is closed
- [x] FR-3.9 Numbered list: `1. ` (any number) makes a `numberedItem`; Enter carries the list on, Enter on an empty item ends it; the number is the position in the run of numbered items
- [x] FR-3.10 Quote: `> ` makes a quote (left bar, italic); Enter goes back to a paragraph
- [~] FR-3.11 Code block: ` ``` ` makes a monospace block on a tinted background; Enter adds a line, Enter on an empty last line leaves it; no heading / bullet / link / tag / reference / URL shortcut applies inside and its text is not indexed for tags, links or references. **No syntax highlighting yet**
- [x] FR-3.13 Inline styles: `**bold**`, `*italic*`, `***both***` and `` `code` `` drawn in the editor (`utils/inline_styles.dart`, used by `CustomTextController`); the markers stay in the text, faint, so export, copy and import are unchanged; links and tags keep their colour inside a style, nothing is styled inside inline code; Ctrl/Cmd+B / I / E wrap or unwrap the selection (`InlineStyles.toggle`), not in code blocks nor in the title. Not done: hiding the markers when the caret is elsewhere; `_italic_` and `__bold__` are not read; `#tags` and `[[links]]` inside inline code are still indexed; search results and the home tiles show the markers
- [x] FR-3.20 To-do block: `BlockType.todoItem` / `todoDone` (the checked state is the type); `[ ] `, `[] `, `[x] ` at the start of a block or after a bullet (`KindFormatter`, a to-do marker wins over a bullet typed before it), slash menu entry, checkbox in `editor/blocks/block.dart` (struck and dimmed when done), Enter continues (unchecked), Markdown import and export as `- [ ]` / `- [x]`, referenceable by `((`. Not done: tabs / indentation of sub-tasks (nesting is flat everywhere), a context-menu entry to tick
- [x] FR-3.21 Open-tasks view (`TaskService`, `components/tasks_page.dart`, checklist button in the home bar): unchecked items of every note grouped by note title with a count, ordered by due date then position, switch for checked ones, tag filter (nested tags included), tick from the list, tap opens the note. Notes in the trash are not there (their rows are out of the tables). Not done: a due-date filter, an "overdue" section on top
- [~] FR-3.22 Due date and local notification: **due date done** (`TaskDue`, `utils/task_due.dart`: `@2026-12-01` or `@2026-12-01 14:30` in the text, set / removed from the block's context menu, coloured, red once past, shown and ordered in the tasks view). **Reminders written, not tested on a device**: `TaskReminders` (`services/task_reminders.dart`) plans from the database every unchecked to-do item whose reminder time (its time, or 9:00 for a date alone) is ahead, at most 60 (iOS keeps 64 pending), and hands the set to a `ReminderBackend`; it plans again 2 s after anything that may change tasks (`TaskReminders.requestResync()`: a note saved, an item ticked, trash / restore, a backup restored, a Markdown import), at start-up and every 6 h, so a reminder is cancelled by the next plan when its item is checked, deleted or loses its date. `LocalNotificationsBackend` (`flutter_local_notifications` **19.5**, `timezone` 0.10, `flutter_timezone`): `zonedSchedule` on Android / iOS / macOS (exact alarms when allowed), a timer per reminder **only while the app runs** on Linux / Windows (the plugin cannot schedule there). Permission asked once, the first time there is a reminder; a refusal is shown on the tasks view with a tap to ask again; bell in the tasks view turns reminders off. A tap opens the note (also when it launched the app). Native setup done by hand from the plugin's README: Android desugaring, permissions and receivers in `AndroidManifest.xml`, iOS `AppDelegate`. **Version note:** the latest plugin (23) needs AGP 9.1.1 and compileSdk 37, this project has AGP 8.9.1, so 19.5 was chosen; moving up means updating the Android toolchain. **To check on devices:** Android 13+ permission and exact-alarm prompts, reboot rescheduling, iOS / macOS prompts, the Windows toast (`appUserModelId`, needs an installed build). Not done: a set time before the due time, a per-item switch, reminders for a repeating task, snooze
- [x] FR-3.23 Find and replace in the open note (`editor/find_replace.dart` for the text side, `editor/widgets/find_replace_bar.dart`, search button in the editor bar and Ctrl/Cmd+F, which takes the selected text): searches as you type (plain text, never a pattern), every occurrence highlighted over its own style and the current one apart (`CustomTextController.setHighlights`), Enter / Shift+Enter and arrows for next / previous, "2 of 5" count, case switch, Escape closes and leaves the caret on the occurrence. Code blocks are searched; images, PDFs, bookmarks and transcluded blocks are not. Replace one (a replacement that holds the searched text is not found again at once) or all: a replace all first saves the note and keeps a `before-replace` version (shown in the history), then changes every block in one step, with an Undo in the message that puts back the blocks not typed in since. Links and tags are re-indexed by the save. **Not done:** searching the backlinks panel or a transcluded block's original. A replace all is one step of the note's undo (FR-3.6)
- [ ] FR-3.23 follow-up: regular expressions in find and replace (a `.*` switch in the bar: an invalid pattern shown as such in the field instead of a count, `$1` groups in the replacement, a pattern matching the empty string finds nothing) and a whole-word switch; `FindReplace` takes the query as plain text today (`RegExp.escape`)
- [ ] FR-3.24 Collapsible blocks, tables, callouts (**Later**)
- [ ] FR-3.25 Spell check: system checker on Android / iOS (`spellCheckConfiguration`), macOS (`NSSpellChecker`) and Windows (`ISpellChecker`, one per language), Hunspell on Linux with the dictionaries shipped in the package; **multilingual** (a word correct in any active language is correct), French + English by default, personal dictionary, not in code / links / tags, off switch
- [x] FR-3.26 `~~strikethrough~~`, `==highlight==` and named links `[text](https://…)` (`InlineStyles.parse`, drawn by `CustomTextController`): markers faint, a link's `[` and `](url)` hidden unless the caret is inside; Ctrl/Cmd+Shift+X / H; a URL pasted over selected words makes a link (`PasteFormatter`); Ctrl/Cmd+click on desktop, a tap on mobile, opens it in the browser; kept as typed by the Markdown export / import; the semantic index reads a link as its text. Only `http(s)` addresses make a named link
- [ ] FR-3.27 Focus mode (F11 or Ctrl/Cmd+Shift+Enter, Esc leaves) and word / character count, reading time, also of the selection
- [ ] FR-3.14 Math (LaTeX), inline and block
- [x] FR-3.15 Image / PDF inserted from the slash menu (file picker, copied into the app, text indexed in the background after the note is saved); a cross on the block removes it
- [x] FR-3.16 Slash menu: `/` at the start of a word (not in the title or in code) lists block types and the image / PDF actions, filtered as you type; arrows, Enter / Tab and Escape drive it, a tap works too
- [~] FR-3.19 Desktop keyboard shortcuts: Ctrl/Cmd+N (quick note), Ctrl/Cmd+D (today), **Ctrl/Cmd+K** go to a note by title or alias (`components/note_switcher.dart`: exact, prefix, word start, then inside; recent notes when empty; works over an open note), **Ctrl/Cmd+F** focuses the home search (an open note keeps its find bar), **Ctrl/Cmd+Shift+↑/↓ or Alt+Shift+↑/↓** moves the block (`RichTextEditorState.moveBlock`, the title stays first, undoable), Enter splits and Backspace at the start merges, Ctrl/Cmd+A then C copies the note, **Ctrl/Cmd+/** and Settings → Keyboard shortcuts list them (`components/shortcuts_help.dart`). `QuickNoteShortcut` takes `when` so that a key is left to the page on top. **Indent is not done:** blocks do not nest yet (see the refactoring section); it comes with nesting
- [x] A new note nobody typed in is not saved (abandoned quick notes no longer clutter the Inbox); an existing note that is emptied is still saved
- [ ] Decide whether a formatting toolbar returns: the editor `AppBar` is now empty and the old toolbar is gone

## 3. Organisation and navigation (spec 4)

- [x] FR-4.1 Home lists root folders and notes
- [x] FR-4.2 Expandable nested folders
- [x] FR-4.3 Drag into folder, onto breadcrumb, back to root
- [x] FR-4.4 Breadcrumbs as navigation and drop targets
- [x] FR-4.5 FAB: new note, quick note (Inbox), image, PDF; it folds back after any action
- [x] FR-4.6 Light / dark theme
- [x] FR-4.7 Sort of the home list (`models/home_sort.dart`, `HomeStateManager.setSort`): manual, title (case and accents ignored), created and last modified (newest first, the latest change of a note's blocks, `BlockDatabase.lastChildChanges`); folders first apart from manual; also in the folders' children and the tag-filtered list; kept in `shared_preferences` (`home.sort`). Menu in the "More" menu of the bar and in the side menu. Not done: a folder's last change only looks at the rows right under it, and a sort per folder
- [x] FR-4.8 Quick capture: "Quick note" action in the + button, app-icon shortcut "New note" (Android and iOS, `quick_actions`) and Ctrl/Cmd+N on the home screen all open an empty note in the Inbox, whatever folder is showing. Ctrl/Cmd+N listens to the hardware keyboard, so it works wherever the focus is, including inside a note and after coming back from one. The app-icon shortcut is **not tested on a device**
- [ ] FR-4.9 Virtualised home list for thousands of items
- [x] FR-4.10 Pinned notes and folders (`PinService`, `components/pinned_section.dart`): a pin button on every note and folder of the home list and grid; the pinned items are a row of chips at the top of the home screen in every folder (hidden during a text search), dragged to reorder, the chip's pin unpins; a pinned folder opens with its breadcrumb (`HomeStateManager.openFolderById`). Stored as the item's `pinned` property (its place), so it goes to the trash and comes back with the item, and is in `cephal.json`. Not done: pinning from inside a note
- [x] FR-4.11 Daily note (`DailyNoteService`): calendar button of the home bar and Ctrl/Cmd+D (home screen; Cmd only on macOS, where Ctrl+D deletes forward); the `Journal` folder is made on first use and found by its `system = journal` property; the note of the day is found by its `daily = 2026-11-24` property, so renaming or moving it never makes a second one; title format in the settings menu (2026-11-24, 24/11/2026 or the long date in the app's language), a title already used gets `(2)`; one empty paragraph under the title. A template can be chosen in the settings menu (FR-6.7). **Not done:** a daily note put in the trash is made again that day, and restoring it then gives two
- [ ] FR-4.12 Two notes side by side on desktop (≥ 1100 px): "Open beside" from links, backlinks, search, tiles, switcher (Shift+Enter); one editor per pane; never the same note twice; block drag between panes; no tabs in v1
- [ ] FR-4.13 Outline of a note (≥ 3 headings): side panel or sheet, tap scrolls, current heading highlighted
- [ ] FR-4.14 `cephal://note/<id>` and `cephal://block/<id>`: "Copy link", scheme registered on the five platforms, opens and scrolls to the block, pasting one inserts the link

## 4. Linking (spec 5)

- [x] FR-5.1 `[[` autocomplete overlay
- [x] FR-5.2 Insert and render `[[Title]]`
- [x] FR-5.3 Tap a link to navigate (saves first)
- [x] FR-5.4 Links indexed on save (`links` table, `LinkDatabase`)
- [x] FR-5.5 Renaming a note (editing its title) rewrites `[[Old]]` to `[[New]]` in all linking blocks, in the same transaction as the save; open editors update their in-memory blocks through `NoteRenameEvents`. Case changes count as a rename
- [x] FR-5.6 Backspace right after a `[[link]]` or `((reference))` deletes all of it, and Delete right before it too (`AtomDeleteFormatter`, works on hardware and soft keyboards)
- [x] FR-5.7 A link to a title with no note is drawn dashed in the error colour; activating it offers to create the note (in the folder of the current note, the Inbox at the root) and opens it. Checked 0.5 s after typing stops, on opening, and after a rename
- [x] FR-5.8 Backlinks panel at the bottom of a note (grouped by source note, block text as context, tap to navigate; hidden when empty)
- [x] FR-5.9 "Unlinked mentions" section under the backlinks: whole-word, case-insensitive mentions in other notes (never a note's title block); "Link" rewrites them to `[[Title]]` (text, full-text index, links table) and open editors follow (`BlockTextEvents`)
- [x] FR-5.10 `((` opens a block search (text blocks only: never a note title, a reference or the block itself) and inserts `((block-id))`
- [~] FR-5.11 A block that is only `((id))` is drawn as a card with the original's text and its note name. **A reference inside a sentence is not transcluded**: it stays as raw `((id))` text in italics (replacing text in a text field would break cursor offsets)
- [x] FR-5.12 Editing the card edits the original: in memory when it is in the same note, in the database otherwise (text, full-text index, tags, links, references), and open editors follow (`BlockTextEvents`)
- [~] FR-5.13 A referenced block shows a link badge with the count (refreshed on opening, after each save and after coming back from another note); tapping it lists the referencing blocks and opens their note. **Opening goes to the note, not scrolled to the block**
- [x] FR-5.14 Deleting a referenced block in a note (empty block or merge) or a note / folder from the home screen asks first and says how many references will break; references to a deleted block read "Deleted block"
- [ ] FR-5.15 `[[Note#Heading]]`: headings in the `[[` autocomplete after `#`, opens scrolled, missing heading shown, kept in Markdown; scrolling to a block shared with FR-5.13 and FR-4.14
- [ ] FR-5.16 Link preview: hover 0.5 s (or Ctrl/Cmd) on desktop, long press on mobile; read-only card, Open / Open beside
- [x] `block_references` table (DB v8, no foreign key on the target so a reference survives its target; backfilled at migration; rebuilt on each save)
- [x] `BlockParser` (`lib/utils/block_parser.dart`) centralises `[[...]]`, `#tag`, `((ref))` parsing and link renaming; the editor and text controller use it

## 5. Tags and properties (spec 6)

- [x] FR-6.1 `#` autocomplete (existing tags, most used first) and distinct colour; a lone `#` at the start of a block stays a heading marker
- [x] FR-6.2 Tags stored on the block (`block_tags`, DB v6, rebuilt on every save and backfilled at migration), aggregated onto the note in queries
- [x] FR-6.3 Nested tags (`#topic/subtopic`); a parent tag counts and lists its children
- [x] FR-6.4 Tags page (tree with counts) and a page per tag listing blocks grouped by note
- [x] FR-6.5 Filter by tag from the search bar: typing `#` suggests tags, a picked (or finished `#tag `) tag becomes a removable chip in the bar; several tags = AND, nested tags included. With text, the search is limited to the notes carrying all the tags; without text the home list shows those notes from every folder. Also available from the Tags page
- [ ] FR-6.5 follow-up: Backspace on an empty search field removes the last tag chip (today only the chip's cross does); to be done if wanted
- [x] FR-6.6 Rename / delete a tag everywhere (text, full-text index, tag index; nested tags follow; delete keeps the words as plain text)
- [x] FR-6.7 Templates (`TemplateService`, `components/template_picker.dart`): a template is an ordinary note of the `Templates` folder (found by its `system = templates` property, made on first use from the picker, can be renamed or moved, sub-folders count). The page button of the + menu picks one and makes a note in the folder showing: titled with the template's title filled in (`(2)` when taken), a copy of its blocks without the title (new ids; images and PDFs share the file) and of the properties the user gave it; `{{date}}` (2026-11-24), `{{time}}` and `{{title}}` are filled in, except in code blocks; tags, references and links of the copies are indexed. The settings menu chooses the daily note's template (`shared_preferences`, a deleted template counts as none). The to-do items of templates are left out of the tasks view and the reminders. A note type is an ordinary property (`type: literature`) that a template carries. **Not done:** templates still show in search, backlinks, mentions and the tag pages; no template for a folder; no other placeholders (no cursor position, no date arithmetic)
- [x] FR-6.8 Aliases (`services/database/note_aliases.dart`, the `aliases` property as a JSON list, edited in the property panel): `NoteTitles.findNoteByTitle` and `LinkDatabase.getNoteIdsByTitles` look at aliases too, so `[[Alias]]` resolves, opens the note, is drawn as resolved and counted by its backlinks; adding or removing an alias rebuilds the `links` rows of the blocks written with it (removed: unresolved, text kept); offered first in the `[[` autocomplete as "alias of Title"; its mentions are listed with the title's and linked as written; unique against every title and alias (case-insensitive), and a title cannot take another note's alias; renaming an alias rewrites `[[old]]` everywhere and in open editors; `aliases: [...]` in the Markdown front matter, read back on import (one already taken is left out), and in `cephal.json` with the other properties. **Not done:** a restored note's aliases are not checked against names taken meanwhile; aliases are not searched by the home search; the open question of spec 19 (offer to rewrite an alias link to the title)

## 6. Search (spec 7)

- [x] FR-7.1 Full-text search, prefix matching (FTS5)
- [x] FR-7.2 Block-type weighted bm25 ranking
- [x] FR-7.3 Results with title and snippet
- [ ] FR-7.4 Fuzzy matching
- [ ] FR-7.5 Filters: tag, date, type, source
- [x] FR-7.6 Search covers text extracted from PDFs and images (full-text index of the media block; the file reference itself is not searchable). A result shows only the file name (with a PDF or image icon), never the extracted text; files are not offered as `[[link]]` targets. Tapping a PDF result opens it, an image result opens its folder
- [ ] FR-7.7 Index rebuild action
- [x] FR-7.8 Local embeddings per block (`lib/semantic/`): bge-micro-v2 run in plain Dart (`bert.dart`, SIMD, no native library, so every platform and the tests run it; its vectors are equal to onnxruntime's on the same model, test fixture `test/fixtures/bge_micro_reference.json`), WordPiece tokenizer (`wordpiece.dart`, accents folded by a table since Dart has no NFD), `model.safetensors` + `vocab.txt` downloaded by `ModelStore` from huggingface.co at a pinned commit with SHA-256 checks, after a dialog that gives the size (35 MB). Vectors are unit length, 384 signed bytes with a scale (`block_embedding`), plus the mean of each note (`note_embedding`, kept in memory). Text blocks only (no code, media, bookmarks), at least three letters, cut at 128 tokens, links read as their title, tags as words. **Speed:** about 6 ms per token on one core of a 2015 laptop i5, 13 times slower than onnxruntime; enough for a few blocks after each save, slow for a first index of a large workspace (see FR-15.3). **Not done:** OCR and PDF text are not embedded; a faster engine (onnxruntime through FFI, or int8 weights) for large first indexes
- [x] FR-7.9 Hybrid search (`services/hybrid_search.dart`, `components/hybrid_result_tile.dart`): with semantic search on, the keyword hits (by note, at the rank of their best block) and the semantic matches are merged by reciprocal rank fusion (k = 60, words weigh 1, meaning 0.8), one list of notes labelled "Words", "Meaning · %" or "Words + meaning" with the passage that explains them. The keyword results wait up to 400 ms for the semantic ones (`HomeStateManager.semanticWait`); later ones are only added at the end, so nothing moves. Semantic part only for at least three letters, after the usual pause. Evaluation (30 hand-written queries on the 50 000 notes, `docs/benchmarks/50k-notes.md`): hit@1 80 % hybrid, 53 % words, 70 % meaning; mixed queries 100 %; the weight of meaning (0.5 to 1.5) made no difference on this set. It found a bug, fixed: a keyword hit on the title of a note in a folder was given to the folder (`BlockContentDatabase._noteOf`), and a tag filter dropped it. **Not done:** a larger evaluation set to tune the weights; rephrased queries are still found only by meaning (40 % first)
- [x] FR-7.10 "Related notes" panel (`components/related_notes_panel.dart`) under the backlinks, reloaded when an update ends
- [x] FR-7.11 Semantic suggestions in the search and in the `[[` menu (`link_search_overlay.dart`), inserted only when chosen
- [x] FR-7.12 Each match shows its closest passage and the similarity as a percent and a bar (`components/semantic_match_tile.dart`)
- [x] FR-7.13 Settings → Semantic search (`components/semantic_settings.dart`): off by default; off deletes every vector; "Delete the downloaded model"
- [x] FR-7.14 `SemanticIndex.update`: after each save and home refresh (2 s after the last), only blocks that are new, changed (`hash` of the prepared text) or moved; batches of 8 with a pause, in the `IsolateEmbedder` isolate; vectors of deleted blocks go by foreign key and the means of their notes are computed again; a running update stops when turned off. Tests: `semantic_engine_test.dart`, `semantic_index_test.dart`, `semantic_ui_test.dart` (the real model when `CEPHAL_MODEL_DIR` is set)
- [ ] FR-7.15 Rediscover section of the home screen: on this day, random note, orphans page
- [ ] FR-7.16 Suggested links in the Related notes panel, "Add link" at the end of the closest block, undoable
- [ ] FR-7.17 Duplicates page: identical text by hash, near duplicates by similarity (≈ 92 %), open side by side, merge or dismiss
- [x] Decided: **bge-micro, downloaded the first time the semantic features are turned on** (off by default), never bundled. Still to do: take the ~160 MB of ONNX files out of git (history rewrite or Git LFS) once the download exists. Was: decide model (MiniLM vs bge-micro), and whether models ship in the app or download on first use (about 160 MB of ONNX files currently in git; consider Git LFS)

## 7. Views (spec 8)

- [x] FR-8.1 Local graph (`graph/local_graph_page.dart`, the hub button of the editor, which saves the note first): the note, the notes it links to and that link to it by `[[links]]` and `((references))`, one or two levels out, its tags and the tags shared by two notes of the graph (tags are not walked through, so a common tag does not pull in half the workspace). Filter chips for links, references and tags. Never sampled. A note with no link says how to make one
- [x] FR-8.2 Global graph (`graph/global_graph_page.dart`, "Graph" in the home menu and the sidebar): every note outside the templates, links, references and the tags carried by two notes or more; filters by kind of edge, tags (notes with all of them, nested tags too) and time (last change of the note or its blocks: 7 days, 30 days, a year). Above 500 nodes the most linked are kept, then by name, and the page says "The 500 most linked notes out of N". A selected note opens over the graph, or "Neighbours" opens its local graph; the graph reloads on return. Measured on 50 000 notes, 100 000 links and 50 000 tags (`docs/benchmarks/50k-notes.md`): local graph 50 to 150 ms, global graph filtered on a tag 0.2 s, whole global graph 3.7 s (the walking and the sampling run in SQLite, in temporary tables; a `links(target_note_id)` index came with schema version 12)
- [x] FR-8.3 Graph as navigation: a tap selects a node (its edges stand out, the others fade) and shows a card with its connections, "Centre here" and "Open"; a tag at the centre shows the notes that carry it (nested tags too); back goes to the previous centre before leaving the page; hover on desktop highlights too
- [ ] FR-8.4 Linked-notes, tag-based and search-driven list views (**Later**, 2026-11-25)
- [ ] FR-8.2 follow-up: tried in tests and the benchmark only; check pan and pinch on a phone, and whether 500 nodes stay smooth there
- [ ] FR-8.2 follow-up: the whole global graph takes 3.7 s on 50 000 notes and 100 000 links (counting every edge to pick the 500 most linked); if that matters, keep the degrees up to date on save instead of counting them each time
- [x] Decided: the app draws the graph itself (custom painter, force-directed layout off the UI thread, no library); the global graph is sampled above about 500 nodes and says so; the local graph is never sampled (FR-8.2, FR-8.5)

## 8. Media and capture (spec 9)

- [x] FR-9.1 Pick image and PDF with the file picker
- [x] FR-9.5 In-app PDF viewer
- [~] FR-9.2 Share target: `CaptureService.handleShared` saves a shared URL as a bookmark, other text as a note (first line = title), images and PDFs as media blocks, all in the Inbox, with a confirmation message; content shared while the app was closed is no longer lost. Android filters cover text, images, PDFs and multiple files. **iOS still needs a Share Extension target in Xcode** (native work, not done); not yet tested on a device
- [~] FR-9.3 OCR runs in the background on every image added (picker or share) and the text is indexed (`MediaIndexer`); failure (e.g. Tesseract not installed on desktop) just leaves the image unindexed. **Not tested on a device**: only the surrounding pipeline is covered by tests
- [x] FR-9.4 PDF text extraction (Syncfusion, in a background isolate) and indexing, covered by a test on a generated PDF. Scanned PDFs without a text layer are not OCRed
- [ ] FR-9.6 PDF annotation (**Later**)
- [ ] FR-9.8 Web page capture: readable text of the page in a note, optional full page archive (**Later**); v1 keeps the bookmark with a preview
- [ ] FR-9.7 Audio notes and transcription (**Later**)
- [ ] FR-9.9 Global capture shortcut on desktop (Ctrl+Alt+N / Cmd+Option+N, changeable), optional tray icon when the window is closed; X11 and Wayland portal on Linux, conflicts reported
- [ ] FR-9.10 Home-screen widget (Android, iOS): New note, Today's note; no note content shown
- [ ] FR-9.11 Document scanner on mobile (ML Kit document scanner, VisionKit): one page = image, several = PDF, then OCR / extraction
- [ ] FR-9.12 Any file as an attachment: file block (icon, name, size, opens with the system app), storage / trash / backup / export / sync like images, text of `.txt` / `.md` / `.csv` indexed, confirmation above 100 MB

## 9. Refactoring (spec 10)

The tree button in the editor's bar (`_refactorMenu` in `editor.dart`) acts on the block the caret was last in; right click (desktop) or long press (phone) on a text block adds the same entries (Turn block into a note, Move block to, Split note here) after Cut / Copy / Paste (`contextMenuBuilder` in `blocks/text.dart`). Image, PDF, bookmark and reference blocks have no such menu yet. `RefactoringService` does the work in one SQLite transaction each and returns an `undo`; blocks keep their id, so references, tags and the links written in them follow. `RefactoringEvents` tells the open editors (including the ones lower in the navigation stack) to reload, or to close when their note is gone, so a stale editor never saves over a refactoring.

- [x] FR-10.1 Promote block to note: asks for a title (suggested from the block's text), creates the note in the same folder, moves the block in under a new title block and leaves a paragraph `[[Title]]` where it was
- [x] FR-10.2 Split note at the cursor: the blocks from the one the caret is in to the end move to a new note; a `[[link]]` to it is left in their place. The first block (the title) cannot be a split point
- [x] FR-10.3 Merge notes: "Merge a note into this one" picks a note by search, asks to confirm, appends its blocks, rewrites `[[Source]]` to `[[Target]]` in every block (text, full-text index, `links` table) and deletes the source note. Merging the open note into another one is not offered
- [x] FR-10.4 Move block between notes with "Move block to…" (note picker with search), from the tree button or from the block's context menu. Moves one block at a time; **no drag-and-drop between notes** (FR-3.4) and no multi-block selection yet
- [x] FR-10.5 Rename note (see FR-5.5)
- [x] FR-10.6 Undo: a message with an Undo button for 10 s after each operation. It is meant to be used right away: text typed in a note created by the operation goes with that note when undone, and a rewritten link is restored only in the blocks the merge changed. Undo is not kept across restarts and there is no redo
- [ ] Blocks that are inside a block (nesting) are not a thing yet, so every refactoring works on a flat list of blocks
- [ ] The refactoring menu is a desktop-style popup in the app bar; check it on a phone

## 10. Storage, export, ownership (spec 11)

- [x] FR-11.1 Local SQLite as source of truth
- [x] FR-11.2 Markdown export (`services/export/markdown_files.dart` for the files, `services/export/item_export.dart` for one note, one folder or everything, `components/export_actions.dart` for saving): the export button on a note or folder tile (on hover, always on phones) and in the editor bar (which saves first), and "Export everything as Markdown" in the backup menu. A note alone is `Title.md`, or `Title.zip` with `attachments/` when it holds images or PDFs; a folder is `Folder.zip` with `Folder/…` and `attachments/`; everything is `Cephal.zip`. Every zip has a `README.txt`. The files are those of the backup's `notes/` folder: folders become directories, one `.md` per note with a YAML front matter (`id`, `type`, `title`, `created`, `updated`, `tags`, `aliases`), `[[links]]` and `#tags` as typed, block references replaced by the text they point to, images and PDFs as relative links, file names made safe and unique (`Title-<id>.md` on a clash). A test exports a folder, imports the zip back and gets the same notes. One note can also be copied to the clipboard (Ctrl/Cmd+A twice, then Ctrl/Cmd+C). **Not done:** no escaping of Markdown characters in the text; empty folders are not written; home-level bookmarks in an exported folder become `.md` files, home-level images and PDFs are only in `attachments/`; **saving was not tried on a phone**
- [x] FR-11.3 Markdown import, two paths (`MarkdownParser`, `MarkdownImporter`):
  - **Paste** (Ctrl/Cmd+V, mobile paste menu) into a note is parsed into blocks (`PasteFormatter` spots it in the input formatters, `RichTextEditorState._pasteMarkdown` inserts); a word, a sentence or a URL still pastes as text.
  - **Import action** ("Import Markdown files…" in the backup menu, `ExportActions.importMarkdown`): picks `.md` files with the file picker and imports them into the folder being shown; the way in on a phone. **Not tried on a phone**
  - **Drag and drop on desktop** (`desktop_drop`): `.md` files and folders of them create notes and folders in the folder dropped on (folder tile, breadcrumb item) or in the folder being shown (`ImportDropRegion` registry, one `DropTarget` on the home screen).
  - Reads headings, lists, numbered items, quotes, fenced code, bookmarks, images and PDFs (relative files are copied), YAML front matter (`title`, `tags`, `created`, `updated`); a title already used gets `(2)`; links resolved after the whole batch. Tests cover the parser, the importer (incl. the `notes/` folder of a backup coming back as the same notes), the paste in a real editor and the drop regions. **The drop itself is not tested with a real file manager** (the OS drag cannot be simulated): only what happens once the paths are known
  - Not done: one line is one block (a hard-wrapped paragraph becomes several blocks); nesting is flattened; tables, callouts and Obsidian `![[embeds]]` / `[[a|alias]]` are kept as text; Markdown files shared to the app are skipped; on a phone, relative images of a picked file are not found (the picker hands over the file alone); dropping on an open note does nothing; no undo of a paste or an import
- [x] FR-11.4 Full backup and restore: the backup button in the home bar writes one hybrid zip (`README.txt`, `manifest.json` v2, the checkpointed `pkm_database.db`, `cephal.json`, `notes/*.md`, `attachments/`); a v1 archive still restores; if the database in the archive is missing or damaged the workspace is rebuilt from `cephal.json` (the user is told); restore checks the archive aside (manifest, schema version not newer, `integrity_check`, no path leaving the folder), asks for confirmation, swaps the files and reopens (older schemas migrate), and puts the previous data back if that fails (`BackupService`, `BackupActions`). **Not tested on a device** (mobile save goes through `FilePicker.saveFile` with bytes, held in memory)
- [x] FR-11.5 JSON export of the full block tree: `cephal.json` in the backup archive (`CephalTree`: nested blocks with id, type, order, dates, text, properties, tags, links, references); a test deletes a whole workspace and rebuilds it from the JSON identically. No separate "export JSON" action
- [~] FR-11.8 Automatic daily backup (`AutoBackupService`, settings in the backup menu → Automatic backup, `components/auto_backup_settings.dart`): on by default; the first check is 15 s after launch and then every hour, so a missed day is made up at the next opening and an app left open past midnight still gets its backup; one per local day; written to `<name>.zip.partial` then renamed, old ones pruned only afterwards (3 / 7 / 14 / 30 kept, files not named `cephal-backup-YYYY-MM-DD.zip` never touched); folder defaults to `backups/` in the app storage and can be changed (a probe write checks it); a failure is stored and shown as a notice on the home screen with a link to the settings. **Not done:** a share action for mobile (no folder picking guarantee, see spec 19: untested on a device), the backup runs on the main isolate (could stutter with a large workspace), and the backups folder is next to the database so it is not a protection against losing the device until the user picks another folder
- [ ] FR-11.9 Optional password-protected backup as a standard AES-256 ZIP (opens in 7-Zip, WinRAR, Keka; not in Windows Explorer or macOS Archive Utility, the app says so). **First check that the Dart `archive` package, or another, writes standard AES ZIPs**; otherwise drop it
- [x] FR-11.10 Trash and version history are in the backup and come back with a restore: both are in the database file of the archive; `cephal.json` holds neither, so a restore that falls back to it starts with an empty trash and no history
- [ ] FR-11.11 **Later** (postponed on 2026-11-25) App lock (code or biometrics, delay setting, hidden in the app switcher, salted hash in secure storage, waiting after wrong codes); the data is **not** encrypted on disk, which is a stated choice
- [x] FR-11.7 Document the export formats: `docs/FORMATS.md` (Markdown files and front matter, the export, the backup archive and its manifest, `cephal.json`, the database tables); every backup archive and Markdown zip export also carries its own `README.txt`

## 11. Synchronisation (spec 12)

- [x] **Design first:** written and accepted in `docs/SYNC_DESIGN.md` (data model, merge rules, migration, protocol, steps); next: the CRDT spike (step 1)
- [ ] FR-12.1 Local-network P2P sync, no server (unmerged work on branch `local-p2p-sync`, 2 commits)
- [ ] FR-12.2 Explicit pairing (code or QR) and encrypted transport
- [ ] FR-12.3 Incremental sync that never blocks local use
- [ ] FR-12.4 Attachment sync
- [ ] FR-12.5 CRDT conflict resolution: scope decided, **text of each block only**; moves, renames and type changes are last-writer-wins, and an edit beats a concurrent delete (FR-12.6)
- [ ] FR-12.6 Reconcile deletes with concurrent edits
- [ ] FR-12.7 Sync status per device and error display
- [ ] FR-12.8 Self-hosted sync server on the Go backend (**Later**; `server/` has one `notes.go` handler and is not integrated)

## 12. Internationalisation and accessibility (spec 14)

- [x] FR-14.1 French and English UI: ARB files in `client/lib/l10n/` (`app_en.arb` is the template, `app_fr.arb`), generated `AppLocalizations`, system language with a manual override (language button in the home bar, saved with `shared_preferences`). Every new user-facing string goes in both ARB files (`test/l10n_test.dart` checks they match). Left in English on purpose: text stored as data (the `Inbox` folder, `Untitled` titles given to captured notes), the Markdown export and debug messages
- [x] FR-14.4 Side menu on wide windows (`components/home_sidebar.dart`): from 840 px wide the home actions move from the bar to a menu at the left (names shown, folded to icons by its top button, state in `shared_preferences` as `sidebar_folded`); the bar keeps the breadcrumb and the back button; the backup and settings menus are shared with the bar (`CephalAppBar.backupMenuItems` / `settingsMenuItems`); narrow windows keep today's note and the tasks in the bar, the rest in a "More" menu (`MenuAnchor`); the breadcrumb (`components/breadcrumb.dart`) folds long paths into a `…` menu. **Not done:** the pinned items and the folder tree are not in the menu yet; the editor keeps its own bar
- [ ] FR-14.3 Font scaling, WCAG AA contrast in both themes, accessible labels

## 13. Performance (spec 15)

- [ ] FR-15.1 Profile typing and navigation in large notes
- [~] FR-15.2 Search latency at 50 000 notes, measured (`test/benchmark/fifty_thousand_notes_test.dart`, report in `docs/benchmarks/50k-notes.md`, 2015 laptop i5, JIT): keyword search median 80 ms, but common words over 100 ms ("football" 130 ms, "United States" 235 ms); a filter on 25 000 notes about 0.9 s (ids through a temporary table); semantic search 60 ms for the query vector and 240 ms for the scan. **To do:** common words and large filters
- [~] FR-15.3 Benchmark with 50 000 notes (Simple English Wikipedia, see `client/tool/benchmark/README.md`). Found and fixed: the home screen read every note of every folder (6.9 s, and SQLite refused the query past 32 766 notes): it now reads one folder level (16 ms at the root, 110 ms for a folder of 1 000 notes); search results open notes from any folder through `HomeStateManager.nodeById`. Semantic index at 50 000 notes: +142 MB in the database, 77 MB of note vectors in memory, 1.7 s to load them at the first search, 0.4 s for the update after a save, 3.6 s for a full check (at most every 2 minutes). **To do:** a first semantic index of 50 000 notes takes about 18 h on one core (a faster engine or several isolates); startup on a phone
- [ ] FR-15.4 Lazy block loading in long notes
- [~] FR-15.5 Throttle background work: the semantic index embeds 8 blocks at a time with a pause, in its own isolate, only the saved note after a save (OCR, extraction and sync not yet)
- [ ] FR-15.6 Startup to a usable home screen in under 2 seconds on a mid-range phone

## 14. Extensibility (spec 16, Later)

- [ ] FR-16.1 Custom commands and scripting
- [ ] FR-16.2 User-defined views
- [ ] FR-16.3 Public local API

## 15. Quality and housekeeping

- [x] Tests: 465 tests in `client/test/` (models and formatters, editor blocks and slash menu, translations, example notes, `BlockParser`, note titles, attachments, links and backlinks, tags, capture and media indexing, FAB folding, Ctrl+N, one-at-a-time guard, backup and restore, Markdown import, refactoring); the data layer is tested against an in-memory SQLite
- [x] CI: `.github/workflows/ci.yml` runs `flutter analyze` and `flutter test`
- [x] `README.md` and `client/README.md` written
- [x] `CLAUDE.md` updated to match the current code
- [x] `plan.md`, `client/CODE_IMPROVEMENTS_SUMMARY.md` and the empty `client/TODO.md` removed (merged here and into the spec)
- [x] Unused dependencies `english_words` and `image_picker` removed
- [x] Backup and restore (and the readable `notes/` folder of the archive), pasting Markdown and dropping Markdown files are in the "Getting started" example notes (`sample_content.dart`, English and French)
- [ ] More tests: the backup menu (widget test), `BlockRepository`, search ranking, the editor and home screens (widget tests need the database singleton, see `BlockDatabase.useDatabaseForTesting`), navigation
- [x] First launch creates a "Getting started" folder with two example notes that explain and use every feature (`SampleContent`, only on a brand-new database, never again once deleted; written in the system language, English or French, FR-14.1). Keep it in sync when a feature lands
- [~] Branches: the squash-merged ones were deleted on 2026-11-24. Left: `local-p2p-sync` (a TCP server + UDP discovery draft, `client/lib/p2p/p2p_manager.dart`, a reference for FR-12.1) and `ai-dev` (`ia/get_model.sh`, the ONNX export of the MiniLM models, to take for FR-7.8); `41-extract-text-from-pdf-automatically` (superseded by `media_indexer.dart`) was deleted too
- [x] Merged branches deleted (local and `origin`)
