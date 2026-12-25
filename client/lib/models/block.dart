enum BlockType {
  note,
  folder,
  paragraph,
  heading1,
  heading2,
  heading3,
  listItem,
  numberedItem,
  quote,
  code,
  // To-do items (FR-3.20): the checked state is the type, so it is saved,
  // searched, exported and synchronised like any other block.
  todoItem,
  todoDone,
  image,
  webbookmark,
  document,
  // Any other file (FR-9.12): its content is the attachment reference, like
  // an image or a PDF.
  file,
  // A recording (FR-9.7): its content is the attachment reference of a WAV
  // file; the transcript follows it as ordinary text blocks.
  audio,
  // A query (FR-8.6): its text is a query, its result is drawn under it and
  // never stored.
  query,
  // A list of to-dos (FR-3.32): it holds the items that follow each other,
  // has no text, and carries how they show (`todo_view`). The editor makes
  // and removes it; Markdown does not see it.
  todoList,
  // A table (FR-3.24, `docs/TABLE_DESIGN.md`): no text; its children are
  // its columns and rows, read through `TableGrid`.
  table,
  // A column of a table: its content is its settings (`ColumnSettings`).
  tableColumn,
  // A row of a table, no text; the first one is the header.
  tableRow,
  // A cell, under its row: one line of text. Its id comes from its row and
  // its column (`TableTree.cellId`).
  tableCell,
  // The vault (FR-11.17, `docs/VAULT_DESIGN.md` §3), read by `VaultStore`
  // only: its header, its items, the encrypted versions of each. Not in
  // any list, search, index or export but as they are, unreadable.
  vault,
  vaultItem,
  vaultRevision,
  // A device that asks for the key of the vault, or is given it (§6.1).
  vaultAccess,
  // A secret of the vault shown in a note (FR-11.17, §7.2): its content is
  // the id of a vault item, nothing else. An ordinary block of its note.
  vaultRef,
  // A type made by a newer version of Cephal, received by sync (FR-12.9,
  // sync design §7.7). Its real name stays in the database and is written
  // back as it was (`Block.rawType`); its note opens read-only. Never
  // stored under this name.
  unknown;

  /// The type named [name], or [unknown] for a name this version does not
  /// know; a missing name is a paragraph.
  static BlockType parse(String? name) =>
      name == null || name.isEmpty
          ? BlockType.paragraph
          : _byName[name] ?? BlockType.unknown;

  /// [name] when it is a type this version does not know: what
  /// `Block.rawType` keeps.
  static String? rawOf(String? name) =>
      parse(name) == BlockType.unknown ? name : null;

  static final _byName = {
    for (final t in BlockType.values)
      if (t != BlockType.unknown) t.name: t,
  };

  /// The names of the types this version knows (sync design §7.7).
  static Iterable<String> get knownNames => _byName.keys;

  /// [knownNames] as an SQL list, for `type NOT IN $knownSql`: the blocks
  /// of a newer version.
  static final knownSql = "(${knownNames.map((n) => "'$n'").join(', ')})";
}

/// The blocks that make up a table under its `table` block (FR-3.24).
const tablePartTypes = {
  BlockType.tableColumn,
  BlockType.tableRow,
  BlockType.tableCell,
};

/// [tablePartTypes] as an SQL list.
const tablePartTypesSql = "('tableColumn', 'tableRow', 'tableCell')";

extension BlockTypeTable on BlockType {
  /// Whether a block of this type is a column, a row or a cell of a table.
  bool get isTablePart => tablePartTypes.contains(this);
}

/// The blocks of the vault (FR-11.17): nothing but `lib/vault/` reads them.
const vaultTypes = {
  BlockType.vault,
  BlockType.vaultItem,
  BlockType.vaultRevision,
  BlockType.vaultAccess,
};

extension BlockTypeVault on BlockType {
  /// Whether a block of this type is part of the vault.
  bool get isVault => vaultTypes.contains(this);
}

/// The block types whose content is an attachment reference
/// (`attachments/<id>/<name>`, FR-2.11): images, PDFs, other files and
/// recordings.
const attachmentTypes = {
  BlockType.image,
  BlockType.document,
  BlockType.file,
  BlockType.audio,
};

/// [attachmentTypes] as an SQL list, for `type IN $attachmentTypesSql`.
const attachmentTypesSql = "('image', 'document', 'file', 'audio')";

extension BlockTypeAttachment on BlockType {
  /// Whether the content of a block of this type is an attachment reference.
  bool get isAttachment => attachmentTypes.contains(this);

  /// Whether a block of this type, inside a note, holds the text that comes
  /// from it as its children: a recording its transcript, a link its page,
  /// an image the text read in it
  /// (`docs/DERIVED_TEXT_DESIGN.md`).
  bool get holdsDerivedText =>
      this == BlockType.audio ||
      this == BlockType.webbookmark ||
      this == BlockType.image;

  /// Whether a block of this type is a card of its own, whose content is an
  /// address and no text to search, edit or read tags in: a link, a file, a
  /// secret of the vault.
  bool get isCard =>
      isAttachment || this == BlockType.webbookmark || isSecret;

  /// Whether a block of this type stands for an item of the vault.
  bool get isSecret => this == BlockType.vaultRef;

  /// Whether the text of a block of this type is kept as typed (FR-3.11,
  /// FR-8.6): no tag, link or reference is read in it, no Markdown shortcut
  /// applies, Enter adds a line.
  bool get isVerbatim => verbatimTypes.contains(this);
}

/// The block types whose text is kept as typed: code, and queries (a
/// `#tag` in a query asks for the tag, it does not tag the note).
const verbatimTypes = {BlockType.code, BlockType.query};

/// [verbatimTypes] as an SQL list, for `type IN $verbatimTypesSql`.
const verbatimTypesSql = "('code', 'query')";

class Block {
  final String id;
  final String? parentId;
  BlockType type;

  /// The name of a type this version does not know ([BlockType.unknown]),
  /// as stored; null for a known type.
  final String? rawType;
  double order;
  final DateTime createdAt;
  DateTime updatedAt;
  Map<String, dynamic>?
  metadata; // For image blocks: {url: '', alt: '', width: '', height: ''}

  Block({
    required this.id,
    required this.parentId,
    this.type = BlockType.paragraph,
    this.rawType,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });

  /// A row of the `block` table.
  factory Block.fromRow(Map<String, Object?> row) {
    final name = row['type'] as String?;
    final type = BlockType.parse(name);
    return Block(
      id: row['id'] as String,
      parentId: row['parent_id'] as String?,
      type: type,
      rawType: BlockType.rawOf(name),
      order: (row['order'] as num).toDouble(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    );
  }

  /// The type as stored: [rawType] for an unknown type.
  String get typeName => typeNameOf(type, rawType);
}

/// The name [type] is stored under: [rawType] when it is
/// [BlockType.unknown] (sync design §7.7).
String typeNameOf(BlockType type, String? rawType) {
  if (type != BlockType.unknown) return type.name;
  if (rawType == null || rawType == BlockType.unknown.name) {
    throw StateError('an unknown block type without its name');
  }
  return rawType;
}
