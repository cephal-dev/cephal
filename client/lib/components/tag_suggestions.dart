import 'package:flutter/material.dart';

/// Tags matching the `#word` being typed in the search bar (FR-6.5). Renders
/// nothing when there is no suggestion.
class TagSuggestions extends StatelessWidget {
  final List<String> tags;
  final void Function(String tag) onSelected;

  const TagSuggestions({
    super.key,
    required this.tags,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          children: [
            for (final tag in tags)
              ActionChip(
                label: Text('#$tag'),
                onPressed: () => onSelected(tag),
              ),
          ],
        ),
      ),
    );
  }
}
