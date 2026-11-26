import 'dart:typed_data';

/// The text of one block as a CRDT (sync design §4.3). The plain text stays
/// in `block_content.content`; this state is only used to merge the edits of
/// several devices.
///
/// States merge by [merge]: the result is the same whatever the order of
/// the merges, and merging a state twice changes nothing.
abstract class TextCrdt {
  /// The replica whose local edits [edit] records.
  String get replica;

  /// The text as it reads.
  String get text;

  /// Records a local edit: the text is now [after]. The change is found by
  /// a diff against [text], so a remote change merged since the editor
  /// loaded the block is kept.
  void edit(String after);

  /// Merges a state encoded by another replica's [encode].
  ///
  /// Throws a [FormatException] when [remote] is not a valid state.
  void merge(Uint8List remote);

  /// The whole state, to store and to send.
  Uint8List encode();
}
