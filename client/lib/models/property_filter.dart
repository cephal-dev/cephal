/// A filter of the home search on a note property (FR-2.9), typed as
/// `key:value` (or `key:"two words"`) in the search bar. An empty [value]
/// asks for the notes that have the property, whatever its value. The key is
/// compared without case; the value matches when the property's value
/// contains it, without case.
class PropertyFilter {
  const PropertyFilter(this.key, [this.value = '']);

  final String key;
  final String value;

  bool get anyValue => value.isEmpty;

  /// How the filter is shown in a chip or a suggestion.
  String get label => anyValue ? '$key:' : '$key: $value';

  /// Whether a property [propertyValue] passes the filter.
  bool matches(String propertyValue) =>
      anyValue || propertyValue.toLowerCase().contains(value.toLowerCase());

  @override
  bool operator ==(Object other) =>
      other is PropertyFilter &&
      other.key.toLowerCase() == key.toLowerCase() &&
      other.value.toLowerCase() == value.toLowerCase();

  @override
  int get hashCode => Object.hash(key.toLowerCase(), value.toLowerCase());

  @override
  String toString() => label;
}
