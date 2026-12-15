/// How a column's text is aligned (FR-3.24), as the separator line of a
/// Markdown table writes it: `---`, `:---`, `:---:`, `---:`.
enum TableAlign { none, left, center, right }

/// A table block (FR-3.24): a header row, then rows of cells of one line of
/// text, and how each column is aligned.
///
/// The block stores the table as Markdown (`| a | b |`). The editor reads
/// and changes a table through this model only, never through its text, so
/// that the storage can later move to one block per cell (FR-3.24, kept in
/// mind) without changing the table's view.
class TableModel {
  TableModel(this.cells, this.aligns)
    : assert(cells.isNotEmpty),
      assert(cells.every((row) => row.length == aligns.length));

  /// The rows, the header first; every row has [columns] cells.
  final List<List<String>> cells;

  /// One per column.
  final List<TableAlign> aligns;

  int get columns => aligns.length;

  /// The rows below the header.
  int get bodyRows => cells.length - 1;

  /// A new table: [columns] columns, a header and [rows] rows, empty.
  factory TableModel.empty({int columns = 3, int rows = 2}) => TableModel([
    for (var r = 0; r <= rows; r++) [for (var c = 0; c < columns; c++) ''],
  ], List.filled(columns, TableAlign.none, growable: true));

  TableModel copy() =>
      TableModel([for (final row in cells) List.of(row)], List.of(aligns));

  // ---------------------------------------------------------------------------
  // Markdown
  // ---------------------------------------------------------------------------

  static final _separatorCell = RegExp(r'^\s*:?-+:?\s*$');

  /// Whether [line] is the separator line under a table's header.
  static bool isSeparator(String line) {
    if (!line.contains('-')) return false;
    final cells = splitRow(line);
    return cells.isNotEmpty && cells.every(_separatorCell.hasMatch);
  }

  /// Whether [line] can be a row of a table: it holds a `|` outside a
  /// `\|`.
  static bool isRow(String line) =>
      line.trimLeft().startsWith('|') || splitRow(line).length > 1;

  /// Whether [lines] begin a Markdown table: a header row, then its
  /// separator line.
  static bool startsTable(List<String> lines) =>
      lines.length >= 2 &&
      lines[0].contains('|') &&
      isRow(lines[0]) &&
      isSeparator(lines[1]);

  /// The table [text] holds, read as kindly as possible: a row with fewer
  /// cells than the widest one is padded, so nothing a merge of two edits
  /// (FR-12.6) left is lost; text that is no table becomes a one-cell
  /// table holding it.
  static TableModel parse(String text) {
    final lines = [
      for (final l in text.replaceAll('\r\n', '\n').split('\n'))
        if (l.trim().isNotEmpty) l,
    ];
    if (lines.isEmpty) return TableModel.empty(columns: 1, rows: 0);
    final separator = lines.length > 1 && isSeparator(lines[1]) ? 1 : -1;
    final aligns = <TableAlign>[
      if (separator == 1) ...splitRow(lines[1]).map(_alignOf),
    ];
    final rows = <List<String>>[
      for (var i = 0; i < lines.length; i++)
        if (i != separator) [for (final c in splitRow(lines[i])) c.trim()],
    ];
    if (rows.isEmpty) rows.add(['']);
    var width = aligns.length;
    for (final row in rows) {
      if (row.length > width) width = row.length;
    }
    if (width == 0) width = 1;
    for (final row in rows) {
      while (row.length < width) {
        row.add('');
      }
    }
    while (aligns.length < width) {
      aligns.add(TableAlign.none);
    }
    return TableModel(rows, aligns);
  }

  /// The cells of a Markdown row: split at each `|` that is not escaped,
  /// the outer pipes dropped, `\|` read back as `|`.
  static List<String> splitRow(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|') && !s.endsWith(r'\|')) {
      s = s.substring(0, s.length - 1);
    }
    final cells = <String>[];
    final current = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == r'\' && i + 1 < s.length && s[i + 1] == '|') {
        current.write('|');
        i++;
      } else if (ch == '|') {
        cells.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    cells.add(current.toString());
    return cells;
  }

  static TableAlign _alignOf(String cell) {
    final s = cell.trim();
    final left = s.startsWith(':');
    final right = s.endsWith(':');
    return left && right
        ? TableAlign.center
        : right
        ? TableAlign.right
        : left
        ? TableAlign.left
        : TableAlign.none;
  }

  static String _separatorOf(TableAlign align) => switch (align) {
    TableAlign.none => '---',
    TableAlign.left => ':---',
    TableAlign.center => ':---:',
    TableAlign.right => '---:',
  };

  /// A cell as written in a row: `|` escaped, line breaks made spaces.
  static String escape(String cell) => cell
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .replaceAll(r'\|', '|')
      .replaceAll('|', r'\|');

  /// The table as Markdown. Cells are not padded to line the columns up: a
  /// change of one cell changes that line only, which keeps the merges of
  /// sync (FR-12.6) and the version history (FR-2.14) to what changed.
  String toMarkdown() {
    String row(List<String> cells) =>
        '|${cells.map((c) => c.isEmpty ? ' ' : ' ${escape(c)} ').join('|')}|';
    return [
      row(cells.first),
      '| ${aligns.map(_separatorOf).join(' | ')} |',
      for (final r in cells.skip(1)) row(r),
    ].join('\n');
  }

  /// Where each cell's text stands in [toMarkdown]: its row, column, and
  /// the start and end of its escaped text.
  List<(int, int, int, int)> cellSpans() {
    final spans = <(int, int, int, int)>[];
    var offset = 0;
    void row(int r) {
      offset += 1; // the opening pipe
      for (var c = 0; c < columns; c++) {
        final text = cells[r][c];
        if (text.isEmpty) {
          spans.add((r, c, offset + 1, offset + 1));
          offset += 2; // ' |'
        } else {
          final escaped = escape(text);
          spans.add((r, c, offset + 1, offset + 1 + escaped.length));
          offset += escaped.length + 3; // ' text |'
        }
      }
      offset += 1; // the line break
    }

    row(0);
    offset += '| ${aligns.map(_separatorOf).join(' | ')} |'.length + 1;
    for (var r = 1; r < cells.length; r++) {
      row(r);
    }
    return spans;
  }

  /// The offset in a cell's [text] of the [escaped] offset in its Markdown:
  /// each `\|` before it stands for one character.
  static int rawOffset(String text, int escaped) {
    var raw = 0;
    var e = 0;
    while (e < escaped && raw < text.length) {
      e += text[raw] == '|' ? 2 : 1;
      raw++;
    }
    return raw;
  }

  // ---------------------------------------------------------------------------
  // Changes
  // ---------------------------------------------------------------------------

  /// Sets the cell at [row] (0 = the header) and [column].
  void setCell(int row, int column, String text) {
    cells[row][column] = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
  }

  /// Adds an empty row at [index] (1 = first row under the header).
  void insertRow(int index) {
    cells.insert(
      index.clamp(1, cells.length),
      List.filled(columns, '', growable: true),
    );
  }

  /// Removes the row at [index]; the header stays, and so does a last row.
  void deleteRow(int index) {
    if (index < 1 || bodyRows <= 1) return;
    cells.removeAt(index);
  }

  /// Moves the row at [from] to [to], both under the header.
  void moveRow(int from, int to) {
    if (from < 1 || to < 1 || from >= cells.length || to >= cells.length) {
      return;
    }
    cells.insert(to, cells.removeAt(from));
  }

  /// Adds an empty column at [index].
  void insertColumn(int index) {
    final at = index.clamp(0, columns);
    for (final row in cells) {
      row.insert(at, '');
    }
    aligns.insert(at, TableAlign.none);
  }

  /// Removes the column at [index]; a last column stays.
  void deleteColumn(int index) {
    if (columns <= 1 || index < 0 || index >= columns) return;
    for (final row in cells) {
      row.removeAt(index);
    }
    aligns.removeAt(index);
  }

  /// Moves the column at [from] to [to].
  void moveColumn(int from, int to) {
    if (from < 0 || to < 0 || from >= columns || to >= columns) return;
    for (final row in cells) {
      row.insert(to, row.removeAt(from));
    }
    aligns.insert(to, aligns.removeAt(from));
  }

  void setAlign(int column, TableAlign align) => aligns[column] = align;
}
