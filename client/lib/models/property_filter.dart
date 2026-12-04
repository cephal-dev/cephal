import 'package:Cephal/query/query_syntax.dart';

/// A filter of the home search on a note property (FR-2.9), typed as
/// `key:value` (or `key:"two words"`) in the search bar. An empty [value]
/// asks for the notes that have the property, whatever its value. The key is
/// compared without case; the value matches when the property's value
/// contains it, without case, or, written `>x`, `>=x`, `<x`, `<=x`, `a..b`,
/// when it compares so as a date, a number or text (FR-8.6). A [negated]
/// filter, typed with a `-` before it, keeps the notes the filter does not.
class PropertyFilter {
  const PropertyFilter(this.key, [this.value = '', this.negated = false]);

  final String key;
  final String value;
  final bool negated;

  bool get anyValue => value.isEmpty;

  /// Whether [value] reads as a test: a comparison written in full.
  static bool valid(String value) {
    try {
      ValueTest.parse(value, value);
      return true;
    } on QueryException {
      return false;
    }
  }

  ValueTest get _test {
    try {
      return ValueTest.parse(value, value);
    } on QueryException {
      return Contains(value);
    }
  }

  /// The same filter, excluding or not.
  PropertyFilter withNegated(bool negated) =>
      PropertyFilter(key, value, negated);

  /// How the filter is shown in a chip or a suggestion (an excluded chip is
  /// marked by its look, not by its label).
  String get label => anyValue ? '$key:' : '$key: $value';

  /// Whether a property [propertyValue] passes the filter, [negated] left
  /// aside: the notes it keeps are those this does not hold for.
  bool matches(String propertyValue) => _test.matches(propertyValue);

  @override
  bool operator ==(Object other) =>
      other is PropertyFilter &&
      other.key.toLowerCase() == key.toLowerCase() &&
      other.value.toLowerCase() == value.toLowerCase() &&
      other.negated == negated;

  @override
  int get hashCode =>
      Object.hash(key.toLowerCase(), value.toLowerCase(), negated);

  @override
  String toString() => negated ? '-$label' : label;
}
