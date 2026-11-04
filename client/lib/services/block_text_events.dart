import 'dart:async';

/// Emitted after the text of a block was rewritten in the database by an
/// action outside its own editor (linking a mention, editing a transcluded
/// block). Open editors holding that block update it in memory, otherwise
/// saving them would restore the old text.
class BlockTextChanged {
  final String blockId;
  final String text;

  const BlockTextChanged(this.blockId, this.text);
}

class BlockTextEvents {
  BlockTextEvents._();

  static final _controller = StreamController<BlockTextChanged>.broadcast();

  static Stream<BlockTextChanged> get stream => _controller.stream;

  static void emit(BlockTextChanged event) => _controller.add(event);
}
