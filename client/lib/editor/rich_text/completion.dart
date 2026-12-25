part of '../rich_text_editor.dart';

/// The lists that open while typing: `[[` for a note, `((` for a block
/// (FR-5.10), `#` for a tag, and the `/` menu (FR-3.16).
mixin _Completion on _EditorBase, _Nesting, _Tables, _Media {
  OverlayEntry? _overlayEntry;
  EditorBlock? _activeLinkBlock;
  int _activeLinkBracketOffset = -1;
  String _linkSearchQuery = '';

  OverlayEntry? _tagOverlayEntry;
  EditorBlock? _activeTagBlock;
  int _activeTagOffset = -1;
  String _tagQuery = '';

  OverlayEntry? _refOverlayEntry;
  EditorBlock? _activeRefBlock;
  int _activeRefOffset = -1;
  String _refQuery = '';

  OverlayEntry? _slashEntry;
  EditorBlock? _slashBlock;
  int _slashOffset = -1;
  String _slashQuery = '';
  int _slashIndex = 0;

  void _onSlashSearchStarted(EditorBlock block, String query, int offset) {
    if (_slashBlock != block || _slashQuery != query) _slashIndex = 0;
    _slashBlock = block;
    _slashOffset = offset;
    _slashQuery = query;

    if (_slashEntry == null) {
      _slashEntry = OverlayEntry(builder: (_) => _buildSlashOverlay());
      Overlay.of(context).insert(_slashEntry!);
    } else {
      _slashEntry!.markNeedsBuild();
    }
  }

  void _onSlashSearchEnded(EditorBlock block) {
    if (_slashBlock == block) _closeSlashOverlay();
  }

  void _closeSlashOverlay() {
    _slashEntry?.remove();
    _slashEntry = null;
    _slashBlock = null;
    _slashOffset = -1;
    _slashQuery = '';
    _slashIndex = 0;
  }

  Widget _buildSlashOverlay() {
    final block = _slashBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: SlashMenuOverlay(
            commands: SlashCommand.filter(
              _slashQuery,
              AppLocalizations.of(context),
            ),
            selected: _slashIndex,
            onSelect: _applySlash,
          ),
        ),
      ),
    );
  }

  /// Runs a command of the menu: removes the `/query` that was typed, then
  /// changes the block's type, or inserts a picked image / PDF after it.
  Future<void> _applySlash(SlashCommand command) async {
    final block = _slashBlock;
    if (block == null) return;
    final start = _slashOffset;
    final text = block.text;
    final cursor = block.selection.baseOffset.clamp(0, text.length);
    _closeSlashOverlay();

    final kept = text.replaceRange(start.clamp(0, text.length), cursor, '');
    block.controller.value = TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: start.clamp(0, kept.length)),
    );

    if (command.isMedia) {
      await _insertMedia(block, command.type);
    } else if (command.type == BlockType.table) {
      insertTable(block);
    } else {
      block.setType(command.type);
      block.focusNode.requestFocus();
    }
  }

  void _onRefSearchStarted(EditorBlock block, String partial, int openOffset) {
    _activeRefBlock = block;
    _activeRefOffset = openOffset;
    _refQuery = partial;

    if (_refOverlayEntry == null) {
      _refOverlayEntry = OverlayEntry(builder: (_) => _buildRefOverlay());
      Overlay.of(context).insert(_refOverlayEntry!);
    } else {
      _refOverlayEntry!.markNeedsBuild();
    }
  }

  void _onRefSearchEnded(EditorBlock block) {
    if (_activeRefBlock == block) _closeRefOverlay();
  }

  void _closeRefOverlay() {
    _refOverlayEntry?.remove();
    _refOverlayEntry = null;
    _activeRefBlock = null;
    _activeRefOffset = -1;
  }

  Widget _buildRefOverlay() {
    final block = _activeRefBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: BlockSearchOverlay(
            query: _refQuery,
            excludeBlockId: block.node.id,
            onSelect: (blockId) {
              block.insertBlockRef(blockId, _activeRefOffset);
              _closeRefOverlay();
            },
          ),
        ),
      ),
    );
  }

  void _onLinkSearchStarted(
    EditorBlock block,
    String partialQuery,
    int bracketOffset,
  ) {
    _activeLinkBlock = block;
    _activeLinkBracketOffset = bracketOffset;
    _linkSearchQuery = partialQuery;

    if (_overlayEntry == null) {
      _overlayEntry = OverlayEntry(builder: (_) => _buildOverlayContent());
      Overlay.of(context).insert(_overlayEntry!);
    } else {
      _overlayEntry!.markNeedsBuild();
    }
  }

  void _onLinkSearchEnded(EditorBlock block) {
    if (_activeLinkBlock == block) _closeLinkOverlay();
  }

  void _closeLinkOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _activeLinkBlock = null;
    _activeLinkBracketOffset = -1;
  }

  Widget _buildOverlayContent() {
    final block = _activeLinkBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: LinkSearchOverlay(
            query: _linkSearchQuery,
            excludeNoteId: widget.node.id,
            onSelect: (noteTitle) {
              block.insertLink(noteTitle, _activeLinkBracketOffset);
              _closeLinkOverlay();
            },
            onDismiss: _closeLinkOverlay,
          ),
        ),
      ),
    );
  }

  void _onTagSearchStarted(EditorBlock block, String partial, int hashOffset) {
    _activeTagBlock = block;
    _activeTagOffset = hashOffset;
    _tagQuery = partial;

    if (_tagOverlayEntry == null) {
      _tagOverlayEntry = OverlayEntry(builder: (_) => _buildTagOverlay());
      Overlay.of(context).insert(_tagOverlayEntry!);
    } else {
      _tagOverlayEntry!.markNeedsBuild();
    }
  }

  void _onTagSearchEnded(EditorBlock block) {
    if (_activeTagBlock == block) _closeTagOverlay();
  }

  /// Closes every autocomplete overlay. Called whenever the focus is about to
  /// move to another block (Enter, arrows, merge, delete): the overlay belongs
  /// to the block that was being typed in.
  @override
  void _closeOverlays() {
    _closeLinkOverlay();
    _closeTagOverlay();
    _closeRefOverlay();
    _closeSlashOverlay();
  }

  /// Closes the autocomplete overlays opened from [block], once it has lost
  /// the focus. The overlays sit inside a [TextFieldTapRegion], so clicking
  /// one of their entries does not take the focus away first.
  void _closeOverlaysOf(EditorBlock block) {
    if (_activeLinkBlock == block) _closeLinkOverlay();
    if (_activeTagBlock == block) _closeTagOverlay();
    if (_activeRefBlock == block) _closeRefOverlay();
    if (_slashBlock == block) _closeSlashOverlay();
  }

  void _closeTagOverlay() {
    _tagOverlayEntry?.remove();
    _tagOverlayEntry = null;
    _activeTagBlock = null;
    _activeTagOffset = -1;
  }

  Widget _buildTagOverlay() {
    final block = _activeTagBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: TagSearchOverlay(
            query: _tagQuery,
            onSelect: (tag) {
              block.insertTag(tag, _activeTagOffset);
              _closeTagOverlay();
            },
          ),
        ),
      ),
    );
  }
}
