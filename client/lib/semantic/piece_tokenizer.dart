/// Text to the ids a model reads (FR-7.8): [WordPiece] for bge-micro,
/// [Unigram] for granite-embedding.
abstract interface class PieceTokenizer {
  /// The ids of [text] with the model's start and end tokens, at most
  /// [maxLength] in all.
  List<int> encode(String text, {int maxLength = 256});
}
