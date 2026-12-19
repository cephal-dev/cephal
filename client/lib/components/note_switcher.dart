import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

/// A note the switcher offers: its title, the folder it is in, and the
/// alias that matched when it was not the title.
class SwitcherNote {
  const SwitcherNote({
    required this.id,
    required this.title,
    this.folder,
    this.alias,
  });

  final String id;
  final String title;
  final String? folder;
  final String? alias;
}

/// Finds notes by title or alias for the switcher (FR-3.19): the exact name
/// first, then names that start with the query, then those with a word that
/// does, then the rest; shorter names first.
class NoteSwitcherSearch {
  NoteSwitcherSearch._();

  static const limit = 20;

  /// With an empty [query], the notes changed last.
  static Future<List<SwitcherNote>> find(
    DatabaseExecutor db,
    String query,
  ) async {
    final q = query.trim().toLowerCase();
    const select = '''
      SELECT b.id AS id, bc.content AS title, pc.content AS folder
      FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      LEFT JOIN block p ON p.id = b.parent_id AND p.type = 'folder'
      LEFT JOIN block_content pc ON pc.block_id = p.id
      WHERE b.type = 'note'
    ''';
    SwitcherNote note(Map<String, Object?> r, {String? alias}) => SwitcherNote(
      id: r['id'] as String,
      title: (r['title'] as String?) ?? '',
      folder: r['folder'] as String?,
      alias: alias,
    );

    if (q.isEmpty) {
      final rows = await db.rawQuery(
        '$select ORDER BY MAX(b.updated_at, bc.updated_at) DESC LIMIT ?',
        [limit],
      );
      return [for (final r in rows) note(r)];
    }

    final rows = await db.rawQuery(
      "$select AND instr(lower(bc.content), ?) > 0",
      [q],
    );
    final found = <String, (int, SwitcherNote)>{};
    for (final r in rows) {
      final n = note(r);
      found[n.id] = (_rank(n.title, q), n);
    }
    // An alias names the note too (FR-6.8).
    final aliasIds = <String, String>{};
    for (final (id, alias) in await NoteAliases.all(db)) {
      if (!alias.toLowerCase().contains(q)) continue;
      final rank = _rank(alias, q);
      if ((found[id]?.$1 ?? 1 << 30) <= rank) continue;
      aliasIds[id] = alias;
      found[id] = (rank, SwitcherNote(id: id, title: '', alias: alias));
    }
    if (aliasIds.isNotEmpty) {
      final marks = List.filled(aliasIds.length, '?').join(', ');
      final filled = <String>{};
      for (final r in await db.rawQuery(
        '$select AND b.id IN ($marks)',
        aliasIds.keys.toList(),
      )) {
        final id = r['id'] as String;
        found[id] = (found[id]!.$1, note(r, alias: aliasIds[id]));
        filled.add(id);
      }
      // An alias of a block that is no note any more.
      found.removeWhere(
        (id, _) => aliasIds.containsKey(id) && !filled.contains(id),
      );
    }
    final ranked =
        found.values.toList()..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          if (c != 0) return c;
          final name = (a.$2.alias ?? a.$2.title).length.compareTo(
            (b.$2.alias ?? b.$2.title).length,
          );
          if (name != 0) return name;
          return a.$2.title.toLowerCase().compareTo(b.$2.title.toLowerCase());
        });
    return [for (final r in ranked.take(limit)) r.$2];
  }

  static int _rank(String name, String q) {
    final n = name.trim().toLowerCase();
    if (n == q) return 0;
    if (n.startsWith(q)) return 1;
    if (RegExp(
      '(^|[^\\p{L}\\p{N}])${RegExp.escape(q)}',
      unicode: true,
    ).hasMatch(n)) {
      return 2;
    }
    return 3;
  }
}

/// The note picked in the switcher, and whether to open it beside the note
/// in use (Shift+Enter, FR-4.12).
typedef SwitcherPick = ({String id, bool beside});

/// "Go to a note" (FR-3.19): Ctrl/Cmd+K, type part of a title or alias,
/// arrows and Enter to open, Shift+Enter (or a Shift / Ctrl / Cmd click) to
/// open beside.
class NoteSwitcher extends StatefulWidget {
  const NoteSwitcher({super.key, this.hint});

  /// The field's hint, when the note is picked for something else than
  /// opening it; null for "Go to a note…".
  final String? hint;

  static Future<SwitcherPick?> pick(BuildContext context, {String? hint}) =>
      showDialog<SwitcherPick>(
        context: context,
        builder: (_) => NoteSwitcher(hint: hint),
      );

  @override
  State<NoteSwitcher> createState() => _NoteSwitcherState();
}

class _NoteSwitcherState extends State<NoteSwitcher> {
  final _controller = TextEditingController();
  List<SwitcherNote> _notes = const [];
  int _index = 0;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final generation = ++_generation;
    final db = await BlockDatabase.instance.database;
    final notes = await NoteSwitcherSearch.find(db, query);
    if (!mounted || generation != _generation) return;
    setState(() {
      _notes = notes;
      _index = 0;
    });
  }

  void _move(int delta) {
    if (_notes.isEmpty) return;
    setState(() => _index = (_index + delta) % _notes.length);
  }

  void _open([int? index, bool? beside]) {
    if (_notes.isEmpty) return;
    final keyboard = HardwareKeyboard.instance;
    Navigator.pop(context, (
      id: _notes[index ?? _index].id,
      beside:
          beside ??
          (keyboard.isShiftPressed ||
              keyboard.isControlPressed ||
              keyboard.isMetaPressed),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Dialog(
      alignment: const Alignment(0, -0.6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown):
                      () => _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp):
                      () => _move(-1),
                  const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                      () => _open(null, true),
                },
                child: TextField(
                  key: const ValueKey('switcher-field'),
                  controller: _controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: widget.hint ?? l10n.switcherHint,
                    prefixIcon: const Icon(Icons.search),
                    border: InputBorder.none,
                  ),
                  onChanged: _search,
                  onSubmitted: (_) => _open(null, false),
                ),
              ),
            ),
            const Divider(height: 1),
            if (_controller.text.trim().isEmpty && _notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.switcherRecent,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ),
            Flexible(
              child:
                  _notes.isEmpty
                      ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(l10n.switcherEmpty),
                      )
                      : ListView.builder(
                        shrinkWrap: true,
                        itemCount: _notes.length,
                        itemBuilder: (context, i) {
                          final n = _notes[i];
                          final title =
                              n.title.trim().isEmpty ? l10n.untitled : n.title;
                          final details = [
                            if (n.alias != null) l10n.switcherAlias(n.alias!),
                            if (n.folder != null) n.folder!,
                          ].join(' · ');
                          return ListTile(
                            key: ValueKey('switcher-${n.id}'),
                            dense: true,
                            selected: i == _index,
                            selectedTileColor: theme.colorScheme.primary
                                .withValues(alpha: 0.1),
                            leading: const Icon(Icons.description_outlined),
                            title: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle:
                                details.isEmpty
                                    ? null
                                    : Text(
                                      details,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                            onTap: () => _open(i),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
