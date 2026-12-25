part of '../rich_text_editor.dart';

/// Voice in a note (FR-9.7): recordings, dictation at the caret, transcripts.
mixin _Voice on _EditorBase, _Nesting, _Tables, _Media {
  /// Dictation (the editor's microphone button, FR-9.7): opens the recorder,
  /// then writes the transcript at the caret of the block that has, or last
  /// had, it, and keeps the recording as an audio block nested under that
  /// block, hidden (a voice recording that shows is `/` "Voice recording").
  Future<void> recordVoiceHere() async {
    if (editorBlocks.isEmpty) return;
    final at =
        editorBlocks[focusedBlockIndex.clamp(0, editorBlocks.length - 1)];
    if (tableOf(at) case final table?) {
      // Nothing nests under a cell: a recording after the table (FR-3.24).
      await VoiceNoteSheet.recordBlock(
        context,
        (wav) => insertVoiceRecording(wav, after: table),
      );
      return;
    }
    final caret = at.selection;
    await VoiceNoteSheet.recordInto(
      context,
      (wav, paragraphs) =>
          insertDictation(wav, paragraphs, into: at, at: caret),
    );
  }

  /// The block types a dictation writes into and nests its recording under.
  static const dictationHosts = VoiceNoteService.dictationHosts;

  /// Whether [block] is a dictation: an audio block nested under a text
  /// block (FR-9.7).
  bool _isDictation(EditorBlock block, Map<String, EditorBlock> byId) {
    if (block.node.type != BlockType.audio) return false;
    final parent = byId[_parentOf(block)];
    return parent != null &&
        !isTitleBlock(parent.node) &&
        dictationHosts.contains(parent.node.type);
  }

  /// The blocks whose dictations are shown, until the note closes.
  final Set<String> _recordingsShown = {};

  void toggleRecordings(EditorBlock block) {
    setState(() {
      if (!_recordingsShown.remove(block.node.id)) {
        _recordingsShown.add(block.node.id);
      }
    });
  }

  /// Writes [paragraphs], the transcript of the WAV at [wavPath], into
  /// [into] at [at] (its end when the selection is not in it), and nests the
  /// recording under it as an audio block, hidden (FR-9.7). Into the title,
  /// or a block that holds no text, it goes into a new paragraph below.
  Future<void> insertDictation(
    String wavPath,
    List<String> paragraphs, {
    EditorBlock? into,
    TextSelection? at,
  }) async {
    final start = into ?? _lastFocusedOrLast();
    if (start == null) return;
    var host = start;
    var caretAt = at;
    final String reference;
    try {
      reference = await AttachmentStore.instance.import(wavPath);
    } catch (e) {
      debugPrint('Adding $wavPath failed: $e');
      return;
    }
    if (!mounted || !editorBlocks.contains(host)) return;
    final spoken = paragraphs.map((p) => p.trim()).where((p) => p.isNotEmpty);
    final words = spoken.join(' ');

    setState(() {
      var index = editorBlocks.indexOf(host);
      if (isTitleBlock(host.node) || !dictationHosts.contains(host.node.type)) {
        final id = IdFactory.generate();
        final node = BlockNode(
          id: id,
          parentId: _newBlockParent(index),
          type: BlockType.paragraph,
          order: host.node.order + 1,
          blockContent: BlockContentFactory.create(blockId: id, content: ''),
          children: [],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        final end = isTitleBlock(host.node) ? index + 1 : _subtreeEnd(index);
        widget.node.children!.insert(end, node);
        editorBlocks.insert(end, _makeEditorBlock(node));
        host = editorBlocks[end];
        index = end;
        caretAt = null;
      }
      final block = host;
      if (words.isNotEmpty) {
        final text = block.text;
        final sel = caretAt;
        final caret =
            sel != null && sel.isValid
                ? sel.baseOffset.clamp(0, text.length)
                : text.length;
        final end =
            sel != null && sel.isValid
                ? sel.extentOffset.clamp(0, text.length)
                : caret;
        final from = caret < end ? caret : end;
        final to = caret < end ? end : caret;
        final before = text.substring(0, from);
        final after = text.substring(to);
        final lead = before.isEmpty || before.endsWith(' ') ? '' : ' ';
        var said = words;
        // Inside a sentence, the capital the transcript starts with goes
        // (not that of a word in capitals); before a full stop, its own.
        final sentenceStart =
            before.trim().isEmpty ||
            RegExp(r'[.!?…:]\s*$').hasMatch(before.trimRight());
        if (!sentenceStart &&
            said.length > 1 &&
            said[1] == said[1].toLowerCase()) {
          said = said[0].toLowerCase() + said.substring(1);
        }
        if (RegExp(r'^\s*[.!?…]').hasMatch(after)) {
          said = said.replaceFirst(RegExp(r'[.!?…]+$'), '');
        }
        final trail =
            after.isEmpty || after.startsWith(RegExp(r'[\s.,;:!?)]'))
                ? ''
                : ' ';
        final inserted = '$lead$said$trail';
        block.controller.value = TextEditingValue(
          text: '$before$inserted$after',
          selection: TextSelection.collapsed(
            offset: before.length + inserted.length - trail.length,
          ),
        );
      }
      final id = IdFactory.generate();
      final audio = BlockNode(
        id: id,
        parentId: block.node.id,
        type: BlockType.audio,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: reference,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      // The first of its children: the place does not show.
      widget.node.children!.insert(index + 1, audio);
      editorBlocks.insert(index + 1, _makeEditorBlock(audio));
      _structureChanged();
    });
    host.focusNode.requestFocus();
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Inserts a voice recording after [after] (the block in use, else the
  /// last one), as a voice note holds it (FR-9.7): an audio block for the
  /// WAV at [wavPath], copied into the app. Its text comes later, through
  /// [addTranscript].
  @override
  Future<({String audioId, String reference})?> insertVoiceRecording(
    String wavPath, {
    EditorBlock? after,
  }) async {
    final anchor = after ?? _lastFocusedOrLast();
    if (anchor == null) return null;
    final audio = await _insertFile(anchor, wavPath, BlockType.audio);
    if (audio == null) return null;
    return (
      audioId: audio.node.id,
      reference: audio.node.blockContent.content!,
    );
  }

  /// The text block the recording [audio] was dictated in, if it was.
  EditorBlock? _dictationHost(EditorBlock audio) {
    final byId = {for (final b in editorBlocks) b.node.id: b};
    return _isDictation(audio, byId) ? byId[_parentOf(audio)] : null;
  }

  /// Whether the text of the recording [audio] can still be written: nothing
  /// is under it, and it was not dictated in a block that holds text.
  bool _lacksText(EditorBlock audio) =>
      !_hasChildren(audio) &&
      (_dictationHost(audio)?.text.trim().isEmpty ?? true);

  /// "Transcribe" under a recording: its text is written in the background
  /// (FR-9.7), once the speech model is there, asked first.
  Future<void> transcribe(EditorBlock audio) async {
    var download = false;
    if (!await Transcriber.current.isReady()) {
      if (!mounted || !await VoiceSettings.confirmDownload(context)) return;
      download = true;
    }
    TranscriptionQueue.instance.add(
      audio.node.id,
      reference: audio.node.blockContent.content,
      download: download,
    );
  }

  /// Puts [paragraphs], the text of the recording [blockId], under it
  /// (derived text design §1), or in the empty block it was dictated in. One
  /// undo step. Folded when the user is writing below, so that the line they
  /// are on does not move away. False when the note has no such recording.
  bool addTranscript(String blockId, List<String> paragraphs) {
    final index = editorBlocks.indexWhere(
      (b) => b.node.id == blockId && b.node.type == BlockType.audio,
    );
    if (index == -1) return false;
    final audio = editorBlocks[index];
    // The text came from elsewhere meanwhile.
    if (!_lacksText(audio)) return true;
    if (_dictationHost(audio) case final host?) {
      final text = paragraphs.join(' ');
      setState(
        () =>
            host.controller.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
      );
      return true;
    }
    final typed = _lastTyped;
    if (typed != null &&
        DateTime.now().difference(typed) < _stillWriting &&
        editorBlocks.skip(index + 1).any((b) => b.focusNode.hasFocus)) {
      _folded.add(blockId);
    }
    _insertParagraphsAfter(audio, paragraphs, under: true);
    return true;
  }
}
