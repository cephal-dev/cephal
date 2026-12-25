part of '../rich_text_editor.dart';

/// Spell check (FR-3.25).
mixin _Spelling on _EditorBase {
  /// Spell checking (FR-3.25): the text last checked of each block, the
  /// blocks waiting to be checked, and the corrections found so far.
  final Map<String, String> _spellChecked = {};
  final Set<EditorBlock> _spellPending = {};
  Timer? _spellTimer;
  final Map<String, List<String>> _corrections = {};

  /// Checks [block] again once the typing pauses, if its text changed.
  void _spellSoon(EditorBlock block) {
    if (_spellChecked[block.node.id] == block.text) return;
    _spellPending.add(block);
    _spellTimer?.cancel();
    _spellTimer = Timer(const Duration(milliseconds: 400), _runSpellCheck);
  }

  /// Checks every block again: the settings or the dictionary changed.
  void _recheckSpelling() {
    if (!mounted) return;
    _spellChecked.clear();
    _corrections.clear();
    _spellPending.addAll(editorBlocks);
    _spellTimer?.cancel();
    _spellTimer = Timer(Duration.zero, _runSpellCheck);
  }

  Future<void> _runSpellCheck() async {
    final blocks = _spellPending.toList();
    _spellPending.clear();
    final checker = SpellChecker.instance;
    for (final block in blocks) {
      if (!mounted) return;
      if (!editorBlocks.contains(block)) continue;
      final text = block.text;
      if (block.isCode || block.referenceId != null) {
        block.controller.misspelled = const [];
        _spellChecked[block.node.id] = text;
        continue;
      }
      final found = await checker.check(text);
      if (!mounted) return;
      _spellChecked[block.node.id] = text;
      block.controller.misspelled = found;
      // Ready for the menu of a right click or a long press.
      for (final (_, _, word) in found) {
        if (_corrections.containsKey(word)) continue;
        _corrections[word] = const [];
        checker.suggestions(word, context: text).then((list) {
          _corrections[word] = list;
        });
      }
    }
  }

  /// The corrections offered for the misspelled word at the caret of
  /// [block], and the action that adds it to the dictionary.
  List<ContextMenuButtonItem> _spellingItems(
    EditorBlock block,
    ContextMenuButtonItem Function(String label, VoidCallback action) item,
  ) {
    final offset = block.selection.baseOffset;
    if (offset < 0) return const [];
    final found = block.controller.misspelledAt(offset);
    if (found == null) return const [];
    final (start, end, word) = found;
    final l10n = AppLocalizations.of(context);
    void replace(String by) {
      final text = block.text;
      if (end > text.length || text.substring(start, end) != word) return;
      block.controller.value = TextEditingValue(
        text: text.replaceRange(start, end, by),
        selection: TextSelection.collapsed(offset: start + by.length),
      );
    }

    return [
      for (final s in (_corrections[word] ?? const <String>[]).take(4))
        item(s, () => replace(s)),
      item(
        l10n.spellAddToDictionary,
        () => SpellChecker.instance.addToDictionary(word),
      ),
    ];
  }
}
