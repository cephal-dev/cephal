import 'package:Cephal/semantic/similarity_scale.dart';
import 'package:flutter_test/flutter_test.dart';

/// The percent of a match (FR-7.12): what the cosine means, not the cosine.
void main() {
  for (final scale in SimilarityScale.values) {
    test('${scale.name}: near 0 with nothing in common, 100 for the same text, '
        'never against the order', () {
      expect(scale.percent(scale.unrelated), 5);
      expect(scale.percent(scale.related), 65);
      expect(scale.percent(1), 100);
      // The rounding of the stored vectors goes a little over.
      expect(scale.percent(1.002), 100);
      expect(scale.percent(0.3), 0);
      expect(scale.percent(-1), 0);
      var last = 0;
      for (var c = 0.0; c <= 1; c += 0.005) {
        final percent = scale.percent(c);
        expect(percent, greaterThanOrEqualTo(last));
        last = percent;
      }
    });
  }
}
