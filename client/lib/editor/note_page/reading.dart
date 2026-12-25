part of '../editor.dart';

/// Focus mode and counts (FR-3.27).
mixin _Reading on _NoteBase {
  /// Focus mode (FR-3.27): nothing but the text, full screen on desktop.
  bool _focusMode = false;

  /// The counts of the note and of the selection, shown in focus mode.
  final ValueNotifier<(TextStats, TextStats?)> _stats = ValueNotifier((
    TextStats.empty,
    null,
  ));
  Timer? _statsTimer;

  void _toggleFocusMode() => _setFocusMode(!_focusMode);

  void _setFocusMode(bool on) {
    if (on == _focusMode) return;
    setState(() => _focusMode = on);
    FullScreen.set(on);
    if (on) _updateStats();
  }

  void _onEdited() {
    if (!_focusMode) return;
    _statsTimer?.cancel();
    _statsTimer = Timer(const Duration(milliseconds: 150), _updateStats);
  }

  void _updateStats() {
    final editor = _editorKey.currentState;
    if (editor == null || !mounted) return;
    final selected = editor.selectionText;
    _stats.value = (
      TextStats.of(editor.bodyTexts),
      selected == null ? null : TextStats.of([selected]),
    );
  }
}
