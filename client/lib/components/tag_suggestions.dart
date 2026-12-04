import 'package:Cephal/models/property_filter.dart';
import 'package:material_ui/material_ui.dart';

/// Tags matching the `#word` being typed in the search bar (FR-6.5), and
/// property filters for the `key:value` being typed (FR-2.9). Renders
/// nothing when there is no suggestion.
class TagSuggestions extends StatelessWidget {
  final List<String> tags;
  final void Function(String tag) onSelected;
  final List<PropertyFilter> properties;
  final void Function(PropertyFilter filter)? onPropertySelected;

  const TagSuggestions({
    super.key,
    required this.tags,
    required this.onSelected,
    this.properties = const [],
    this.onPropertySelected,
  });

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty && properties.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final tag in tags)
              ActionChip(
                label: Text('#$tag'),
                onPressed: () => onSelected(tag),
              ),
            for (final filter in properties)
              ActionChip(
                key: ValueKey('property-suggestion-${filter.label}'),
                avatar: Icon(
                  Icons.tune,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                label: Text(filter.toString()),
                onPressed: () => onPropertySelected?.call(filter),
              ),
          ],
        ),
      ),
    );
  }
}
