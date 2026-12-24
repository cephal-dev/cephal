/// `README.txt` of the hybrid archive: describes every part so that the
/// backup stays readable without Cephal (FR-11.7).
const archiveReadme = '''
CEPHAL BACKUP
=============

This zip archive is a complete copy of a Cephal workspace. It is made only of
open formats (zip, JSON, Markdown, SQLite) and can be read without Cephal.

Contents
--------

manifest.json
    What this archive is: "format" ("cephal-backup"), "formatVersion",
    "dbVersion" (the SQLite schema version) and "createdAt" (UTC).

notes/
    Every note as a Markdown file, in the same folders as in Cephal. Each file
    starts with a YAML front matter (id, type, title, created, updated, tags,
    aliases) between two "---" lines, then the text. [[Note]] is a link to a note and
    #tag a tag (the same syntax as Obsidian, Logseq and Foam). A block that
    quotes another block with ((id)) is written as the quoted text. Images and
    PDFs are links to the attachments/ folder. This folder is a readable copy:
    changing a file here does not change what Cephal restores.

cephal.json
    The whole block tree, with nothing left out: every block with its id,
    type, order, dates, text, properties, tags, links and block references,
    nested under its parent. Cephal can rebuild the workspace from this file
    alone. Format: see "cephal.json" below.

pkm_database.db
    The SQLite 3 database Cephal uses, as it was when the backup was made.
    This is what Cephal restores first. Open it with any SQLite tool.

attachments/
    The images and PDFs, as attachments/<id>/<file name>. The same files are
    linked from notes/ and referenced by the blocks of cephal.json.

cephal.json
-----------

    {
      "format": "cephal-tree", "formatVersion": 1, "dbVersion": 8,
      "exportedAt": "2026-11-05T18:02:11.000Z",
      "blocks": [ <block>, ... ]
    }

    block = {
      "id": "<uuid>",
      "type": "note | folder | paragraph | heading1 | heading2 | heading3 |
               listItem | numberedItem | todoItem | todoDone | quote | code | image | webbookmark |
               document | file | audio | ... (docs/FORMATS.md lists them all)",
      "order": 1.5,                  position among the siblings
      "createdAt": "<ISO 8601 UTC>", "updatedAt": "<ISO 8601 UTC>",
      "content": "<text>",          title of a note or folder, URL of a
                                     bookmark, attachments/... of an image
                                     or PDF
      "properties": {"key": "value"},   (only when there are some)
      "tags": ["topic/sub"],            lowercase, without "#"
      "links": ["<note id>"],           notes linked with [[Title]]
      "references": ["<block id>"],     blocks quoted with ((id))
      "children": [ <block>, ... ]
    }

    A note's children are its blocks, in order; the first one is the title.
    A folder's children are its notes and folders.
''';
