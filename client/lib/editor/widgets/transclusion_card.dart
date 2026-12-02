import 'package:Cephal/l10n/app_localizations.dart';
import 'dart:async';

import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/models/referenced_block.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_reference_database.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// A block whose whole text is `((block-id))`, shown as the content of the
/// referenced block (FR-5.11). Editing it edits the original (FR-5.12): in
/// memory when the original is in the same note, in the database otherwise.
/// A reference to a block that no longer exists reads "Deleted block"
/// (FR-5.14).
class TransclusionCard extends StatefulWidget {
  final EditorBlock host;

  const TransclusionCard({super.key, required this.host});

  @override
  State<TransclusionCard> createState() => _TransclusionCardState();
}

class _TransclusionCardState extends State<TransclusionCard> {
  static const _saveDelay = Duration(milliseconds: 700);

  final TextEditingController _field = TextEditingController();
  late final String _targetId;

  /// The original, when it is a block of the note being edited.
  EditorBlock? _local;
  ReferencedBlock? _remote;
  bool _loading = true;

  /// The original's children, shown read-only under it (FR-3.28).
  List<String> _children = const [];
  int _deeper = 0;
  Timer? _saveTimer;
  String? _pending;
  StreamSubscription<BlockTextChanged>? _events;

  @override
  void initState() {
    super.initState();
    _targetId = widget.host.referenceId!;
    _local = widget.host.findBlock?.call(_targetId);

    if (_local != null) {
      _field.text = _local!.controller.text;
      _local!.controller.addListener(_syncFromLocal);
      _loading = false;
      _loadChildren();
    } else {
      _load();
      _events = BlockTextEvents.stream.listen((e) {
        if (e.blockId == _targetId && e.text != _field.text) {
          _setField(e.text);
        }
      });
    }
  }

  Future<void> _load() async {
    final block = await BlockReferenceDatabase.instance.lookup(_targetId);
    if (!mounted) return;
    setState(() {
      _remote = block;
      _loading = false;
      if (block != null) _field.text = block.text;
    });
    if (block != null) await _loadChildren();
  }

  Future<void> _loadChildren() async {
    try {
      final found = await BlockReferenceDatabase.instance.childrenOf(_targetId);
      if (!mounted || found.children.isEmpty) return;
      setState(() {
        _children = found.children;
        _deeper = found.deeper;
      });
    } catch (e) {
      debugPrint('Children of a reference not read: $e');
    }
  }

  void _setField(String text) {
    _field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: _field.selection.baseOffset.clamp(0, text.length),
      ),
    );
  }

  /// The original was edited in its own block of this note.
  void _syncFromLocal() {
    final text = _local!.controller.text;
    if (text != _field.text) _setField(text);
  }

  void _onEdited(String text) {
    final local = _local;
    if (local != null) {
      if (local.controller.text != text) local.controller.text = text;
      return;
    }
    _pending = text;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, _flush);
  }

  Future<void> _flush() async {
    final text = _pending;
    _saveTimer?.cancel();
    _pending = null;
    if (text == null) return;
    await BlockReferenceDatabase.instance.updateText(_targetId, text);
  }

  @override
  void dispose() {
    _local?.controller.removeListener(_syncFromLocal);
    _events?.cancel();
    // Leaving the note must not lose the last keystrokes.
    _flush();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final missing = !_loading && _local == null && _remote == null;
    final noteId = _local != null ? null : _remote?.noteId;
    final noteTitle = _remote?.noteTitle ?? '';

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(left: BorderSide(color: scheme.tertiary, width: 3)),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.format_quote, size: 14, color: scheme.tertiary),
              const SizedBox(width: 4),
              Expanded(
                child: InkWell(
                  onTap:
                      noteId == null
                          ? null
                          : () => widget.host.onReferenceTapped?.call(noteId),
                  child: Text(
                    missing
                        ? AppLocalizations.of(context).reference
                        : (_local != null
                            ? AppLocalizations.of(context).thisNote
                            : (noteTitle.isEmpty
                                ? AppLocalizations.of(context).untitled
                                : noteTitle)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.tertiary,
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 16),
                tooltip: AppLocalizations.of(context).removeReference,
                visualDensity: VisualDensity.compact,
                onPressed: () => widget.host.controller.text = '',
              ),
            ],
          ),
          if (_loading)
            const SizedBox(height: 18)
          else if (missing)
            Text(
              AppLocalizations.of(context).deletedBlock,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontStyle: FontStyle.italic,
                color: scheme.outline,
              ),
            )
          else
            TextField(
              controller: _field,
              onChanged: _onEdited,
              maxLines: null,
              inputFormatters: [FilteringTextInputFormatter.deny('\n')],
              decoration: const InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
              ),
              style: theme.textTheme.bodyLarge,
            ),
          // The original's children, read-only; deeper ones are counted
          // (nesting design §6). A tap opens the original's note.
          for (final child in _children)
            InkWell(
              onTap:
                  noteId == null
                      ? null
                      : () => widget.host.onReferenceTapped?.call(noteId),
              child: Padding(
                padding: const EdgeInsets.only(left: 14, top: 2),
                child: Text(
                  '•  $child',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          if (_deeper > 0)
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 2),
              child: Text(
                '+$_deeper',
                key: const ValueKey('transclusion-deeper'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.outline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
