/// The similarity of two texts as people read it: around 5 % for texts that
/// have nothing in common, 65 % for texts on the same subject, 100 % for the
/// same text (FR-7.12).
///
/// The model's own figure, the cosine, says something else. Its vectors have
/// a large part in common, so two unrelated texts are already around 0.55:
/// only the order and the distance to that floor mean something. This goes
/// by straight lines through three measured points, so a closer note always
/// has the higher figure. It never changes what is found, nor in which order.
///
/// Measured on 300 articles of the French Wikipedia with the model of
/// `ModelStore` (`docs/semantic/README.md`): another model needs other
/// points.
enum SimilarityScale {
  /// A few words against a passage.
  search(unrelated: 0.50, related: 0.65),

  /// A note, by the mean of its passages, against a passage of another.
  notes(unrelated: 0.57, related: 0.76);

  const SimilarityScale({required this.unrelated, required this.related});

  /// The median cosine of two texts of different articles, and of the same.
  final double unrelated;
  final double related;

  static const _low = 5.0;
  static const _high = 65.0;

  int percent(double cosine) {
    final double value;
    if (cosine <= related) {
      value =
          _low + (cosine - unrelated) / (related - unrelated) * (_high - _low);
    } else {
      value = _high + (cosine - related) / (1 - related) * (100 - _high);
    }
    return value.round().clamp(0, 100);
  }
}
