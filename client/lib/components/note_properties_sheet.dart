import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';
import 'package:Cephal/utils/text_stats.dart';
import 'package:material_ui/material_ui.dart';

/// The property panel of a note (FR-2.9): its aliases (FR-6.8) and the
/// key / value properties the user gave it. Every change is saved at once.
class NotePropertiesSheet extends StatefulWidget {
  const NotePropertiesSheet({super.key, required this.noteId, this.stats});

  final String noteId;

  /// The counts of the note (FR-3.27), shown at the top when given.
  final TextStats? stats;

  /// Shows the panel of [noteId] as a bottom sheet; completes when it closes.
  static Future<void> show(
    BuildContext context,
    String noteId, {
    TextStats? stats,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => NotePropertiesSheet(noteId: noteId, stats: stats),
  );

  @override
  State<NotePropertiesSheet> createState() => _NotePropertiesSheetState();
}

class _NotePropertiesSheetState extends State<NotePropertiesSheet> {
  List<String> _aliases = const [];
  Map<String, String> _properties = const {};
  bool _loaded = false;
  final _newAlias = TextEditingController();
  String? _aliasError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newAlias.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await BlockDatabase.instance.database;
    final aliases = await NoteAliases.of(db, widget.noteId);
    final properties = await BlockPropertyDatabase.userValues(
      db,
      widget.noteId,
    );
    if (!mounted) return;
    setState(() {
      _aliases = aliases;
      _properties = properties;
      _loaded = true;
    });
  }

  String _problemText(AppLocalizations l10n, AliasProblem problem) =>
      switch (problem) {
        AliasProblem.empty => l10n.aliasEmpty,
        AliasProblem.invalid => l10n.aliasInvalid,
        AliasProblem.alreadyThisNote => l10n.aliasAlreadyThisNote,
        AliasProblem.taken => l10n.aliasTaken,
      };

  Future<void> _addAlias() async {
    final l10n = AppLocalizations.of(context);
    final text = _newAlias.text.trim();
    if (text.isEmpty) return;
    final problem = await NoteAliases.add(widget.noteId, text);
    if (!mounted) return;
    if (problem != null) {
      setState(() => _aliasError = _problemText(l10n, problem));
      return;
    }
    _newAlias.clear();
    setState(() => _aliasError = null);
    await _load();
  }

  Future<void> _removeAlias(String alias) async {
    await NoteAliases.remove(widget.noteId, alias);
    await _load();
  }

  Future<void> _renameAlias(String alias) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final renamed = await _askText(
      context,
      title: l10n.aliasRenameTitle,
      initial: alias,
      hint: l10n.aliasRenameHint,
    );
    if (renamed == null || renamed.trim() == alias) return;
    final problem = await NoteAliases.rename(widget.noteId, alias, renamed);
    if (!mounted) return;
    if (problem != null) {
      messenger?.showSnackBar(
        SnackBar(content: Text(_problemText(l10n, problem))),
      );
      return;
    }
    await _load();
  }

  Future<void> _editProperty({String? key}) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder:
          (context) => _PropertyDialog(
            initialKey: key,
            initialValue: key == null ? '' : _properties[key] ?? '',
            taken: {
              for (final k in _properties.keys)
                if (k != key) k.toLowerCase(),
            },
          ),
    );
    if (result == null) return;
    final (newKey, value) = result;
    final db = await BlockDatabase.instance.database;
    await db.transaction((txn) async {
      if (key != null && key != newKey) {
        await BlockPropertyDatabase.deleteValue(txn, widget.noteId, key);
      }
      await BlockPropertyDatabase.setValue(txn, widget.noteId, newKey, value);
    });
    if (!mounted) return;
    await _load();
  }

  Future<void> _deleteProperty(String key) async {
    final db = await BlockDatabase.instance.database;
    await BlockPropertyDatabase.deleteValue(db, widget.noteId, key);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (!_loaded) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.stats != null) ...[
                Text(
                  statsLine(l10n, widget.stats!),
                  key: const ValueKey('note-stats'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(l10n.aliasesTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l10n.aliasesHint, style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              if (_aliases.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final alias in _aliases)
                      InputChip(
                        key: ValueKey('alias-$alias'),
                        label: Text(alias),
                        tooltip: l10n.aliasRenameTitle,
                        onPressed: () => _renameAlias(alias),
                        onDeleted: () => _removeAlias(alias),
                        deleteButtonTooltipMessage: l10n.aliasRemove,
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('alias-new'),
                controller: _newAlias,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: l10n.aliasAddHint,
                  errorText: _aliasError,
                  suffixIcon: IconButton(
                    key: const ValueKey('alias-add'),
                    tooltip: l10n.aliasAdd,
                    icon: const Icon(Icons.add),
                    onPressed: _addAlias,
                  ),
                ),
                onChanged: (_) {
                  if (_aliasError != null) setState(() => _aliasError = null);
                },
                onSubmitted: (_) => _addAlias(),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.propertiesTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('property-add'),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.propertyAdd),
                    onPressed: () => _editProperty(),
                  ),
                ],
              ),
              if (_properties.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.propertiesEmpty,
                    style: theme.textTheme.bodySmall,
                  ),
                )
              else
                for (final MapEntry(:key, :value) in _properties.entries)
                  ListTile(
                    key: ValueKey('property-$key'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(key),
                    subtitle: Text(value),
                    onTap: () => _editProperty(key: key),
                    trailing: IconButton(
                      tooltip: l10n.propertyDelete,
                      icon: const Icon(Icons.close),
                      onPressed: () => _deleteProperty(key),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for one line of text; null when cancelled.
Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String initial,
  String? hint,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      return AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              onSubmitted: (v) => Navigator.pop(context, v),
            ),
            if (hint != null) ...[
              const SizedBox(height: 8),
              Text(hint, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l10n.save),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}

/// Adds or edits one property: a key (not one the app uses) and a value.
class _PropertyDialog extends StatefulWidget {
  const _PropertyDialog({
    required this.initialKey,
    required this.initialValue,
    required this.taken,
  });

  final String? initialKey;
  final String initialValue;

  /// Keys the note already has (lower case), other than the one edited.
  final Set<String> taken;

  @override
  State<_PropertyDialog> createState() => _PropertyDialogState();
}

class _PropertyDialogState extends State<_PropertyDialog> {
  late final _key = TextEditingController(text: widget.initialKey ?? '');
  late final _value = TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final key = _key.text.trim();
    if (key.isEmpty) {
      setState(() => _error = l10n.propertyKeyEmpty);
      return;
    }
    if (key.startsWith(BlockPropertyDatabase.internalPrefix)) {
      setState(() => _error = l10n.propertyKeyReserved);
      return;
    }
    if (BlockPropertyDatabase.isInternal(key) ||
        widget.taken.contains(key.toLowerCase())) {
      setState(() => _error = l10n.propertyKeyTaken);
      return;
    }
    Navigator.pop(context, (key, _value.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(
        widget.initialKey == null ? l10n.propertyAdd : l10n.propertyEdit,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('property-key'),
            controller: _key,
            autofocus: widget.initialKey == null,
            decoration: InputDecoration(
              labelText: l10n.propertyKey,
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('property-value'),
            controller: _value,
            autofocus: widget.initialKey != null,
            decoration: InputDecoration(labelText: l10n.propertyValue),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('property-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "120 words · 640 characters · 1 min read" (FR-3.27).
String statsLine(AppLocalizations l10n, TextStats stats) => [
  l10n.statsWords(stats.words),
  l10n.statsCharacters(stats.characters),
  if (stats.words > 0) l10n.statsReading(stats.readingMinutes),
].join(' · ');
