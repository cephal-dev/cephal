import 'package:Cephal/editor/find_replace.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// The find and replace bar of the open note (FR-3.23): searches as the user
/// types, highlights every occurrence, moves between them, replaces one or
/// all of them.
class FindReplaceBar extends StatefulWidget {
  const FindReplaceBar({
    super.key,
    required this.editor,
    required this.onClose,
    required this.beforeReplaceAll,
  });

  /// The editor of the note; it may be built again (after a refactoring).
  final RichTextEditorState? Function() editor;

  /// Called after the bar removed its highlights.
  final VoidCallback onClose;

  /// Runs before every block is changed: keeps a version of the note, so that
  /// a replace all can also be undone from the history (FR-2.14).
  final Future<void> Function() beforeReplaceAll;

  @override
  State<FindReplaceBar> createState() => FindReplaceBarState();
}

class FindReplaceBarState extends State<FindReplaceBar> {
  final _query = TextEditingController();
  final _replacement = TextEditingController();
  final _queryFocus = FocusNode();
  final _replaceFocus = FocusNode();

  bool _caseSensitive = false;
  bool _showReplace = false;
  List<FindMatch> _matches = const [];
  int _current = -1;

  /// A refresh is already planned for the end of this frame.
  bool _refreshPlanned = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _queryFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _replacement.dispose();
    _queryFocus.dispose();
    _replaceFocus.dispose();
    super.dispose();
  }

  String _lastQuery = '';

  void _onQueryChanged() {
    if (_query.text == _lastQuery) return;
    _lastQuery = _query.text;
    _search(from: null);
  }

  /// Puts the focus back in the search field, with [text] in it when given
  /// (the selection of the note, on Ctrl/Cmd+F).
  void focusQuery({String? text}) {
    if (text != null && text.isNotEmpty) _query.text = text;
    _query.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _query.text.length,
    );
    _queryFocus.requestFocus();
  }

  /// The text of the note changed: search again, staying on the same
  /// occurrence. Done at the end of the frame, once every block has its text.
  void refresh() {
    if (_refreshPlanned) return;
    _refreshPlanned = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshPlanned = false;
      if (!mounted) return;
      final current = _currentMatch;
      _search(from: current == null ? null : (current.block, current.start));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  FindMatch? get _currentMatch =>
      _current >= 0 && _current < _matches.length ? _matches[_current] : null;

  /// Searches the note. [from] (block, offset) is where the occurrence to
  /// show should start at the earliest; null shows the first one.
  void _search({required (int, int)? from, bool reveal = true}) {
    final editor = widget.editor();
    if (editor == null) return;
    final matches = editor.find(_query.text, caseSensitive: _caseSensitive);
    final current =
        from == null
            ? (matches.isEmpty ? -1 : 0)
            : FindReplace.indexFrom(matches, from.$1, from.$2);
    setState(() {
      _matches = matches;
      _current = current;
    });
    editor.showFound(matches, current);
    if (reveal && from == null && current != -1) {
      editor.revealFound(matches[current]);
    }
  }

  void _move(int step) {
    if (_matches.isEmpty) return;
    final editor = widget.editor();
    if (editor == null) return;
    setState(() {
      _current = (_current + step) % _matches.length;
      if (_current < 0) _current += _matches.length;
    });
    editor.showFound(_matches, _current);
    editor.revealFound(_matches[_current]);
  }

  void next() => _move(1);
  void previous() => _move(-1);

  void _replaceCurrent() {
    final match = _currentMatch;
    final editor = widget.editor();
    if (match == null || editor == null) return;
    final replacement = _replacement.text;
    editor.replaceFound(match, replacement);
    // The next occurrence is after the text just put in: a replacement that
    // holds what is searched is not found again at once.
    _search(from: (match.block, match.start + replacement.length));
    final current = _currentMatch;
    if (current != null) editor.revealFound(current);
  }

  Future<void> _replaceAll() async {
    if (_matches.isEmpty) return;
    final editor = widget.editor();
    if (editor == null) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final query = _query.text;
    final replacement = _replacement.text;
    final caseSensitive = _caseSensitive;

    await widget.beforeReplaceAll();
    if (!mounted) return;
    final count = editor.find(query, caseSensitive: caseSensitive).length;
    final changed = editor.replaceAllFound(
      query,
      replacement,
      caseSensitive: caseSensitive,
    );
    _search(from: null, reveal: false);
    if (changed.isEmpty) return;

    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.replacedCount(count)),
          duration: const Duration(seconds: 10),
          // With an action a bar would stay until dismissed, hours later.
          persist: false,
          action: SnackBarAction(
            label: l10n.refactorUndo,
            onPressed: () {
              widget.editor()?.undoReplaceAll(changed);
              if (mounted) refresh();
            },
          ),
        ),
      );
  }

  /// Removes the highlights and puts the caret on the occurrence the bar was
  /// on.
  void close() {
    final editor = widget.editor();
    final match = _currentMatch;
    editor?.clearFound();
    if (editor != null && match != null) editor.focusFound(match);
    widget.onClose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event, {required bool find}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      close();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      // Plain Enter arrives as the field's submit action (also on a phone).
      if (HardwareKeyboard.instance.isShiftPressed) {
        if (find) previous();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hasQuery = _query.text.isNotEmpty;
    final status =
        !hasQuery
            ? ''
            : _matches.isEmpty
            ? l10n.findNoResults
            : l10n.findCount(_current + 1, _matches.length);

    InputDecoration decoration(String hint, IconData icon) => InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, size: 20),
      isDense: true,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    );

    final findRow = Row(
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          key: const ValueKey('find-toggle-replace'),
          tooltip: l10n.findToggleReplace,
          icon: Icon(_showReplace ? Icons.expand_less : Icons.expand_more),
          onPressed: () => setState(() => _showReplace = !_showReplace),
        ),
        Expanded(
          child: Focus(
            onKeyEvent: (node, event) => _onKey(node, event, find: true),
            child: TextField(
              key: const ValueKey('find-query'),
              controller: _query,
              focusNode: _queryFocus,
              decoration: decoration(l10n.findHint, Icons.search).copyWith(
                // The count sits in the field: the bar must fit on a phone.
                suffix: Text(
                  status,
                  key: const ValueKey('find-status'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color:
                        hasQuery && _matches.isEmpty
                            ? theme.colorScheme.error
                            : null,
                  ),
                ),
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => next(),
              // Keep the focus in the field after Enter.
              onEditingComplete: () {},
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          key: const ValueKey('find-case'),
          tooltip: l10n.findMatchCase,
          isSelected: _caseSensitive,
          icon: const Text('Aa', style: TextStyle(fontWeight: FontWeight.w600)),
          onPressed: () {
            setState(() => _caseSensitive = !_caseSensitive);
            _search(from: null);
          },
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          key: const ValueKey('find-previous'),
          tooltip: l10n.findPrevious,
          icon: const Icon(Icons.keyboard_arrow_up),
          onPressed: _matches.isEmpty ? null : previous,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          key: const ValueKey('find-next'),
          tooltip: l10n.findNext,
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: _matches.isEmpty ? null : next,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          key: const ValueKey('find-close'),
          tooltip: l10n.findClose,
          icon: const Icon(Icons.close),
          onPressed: close,
        ),
      ],
    );

    final replaceRow = Padding(
      padding: const EdgeInsets.only(left: 48, top: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Focus(
              onKeyEvent: (node, event) => _onKey(node, event, find: false),
              child: TextField(
                key: const ValueKey('find-replacement'),
                controller: _replacement,
                focusNode: _replaceFocus,
                decoration: decoration(l10n.replaceHint, Icons.find_replace),
                onSubmitted: (_) => _replaceCurrent(),
                onEditingComplete: () {},
              ),
            ),
          ),
          OutlinedButton(
            key: const ValueKey('replace-one'),
            onPressed: _currentMatch == null ? null : _replaceCurrent,
            child: Text(l10n.replaceOneAction),
          ),
          FilledButton.tonal(
            key: const ValueKey('replace-all'),
            onPressed: _matches.isEmpty ? null : _replaceAll,
            child: Text(l10n.replaceAllAction),
          ),
        ],
      ),
    );

    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [findRow, if (_showReplace) replaceRow],
        ),
      ),
    );
  }
}
