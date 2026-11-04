import 'package:Cephal/models/tag.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/home_state_manager.dart';

import 'package:flutter/material.dart';

/// Chips for the tags currently filtering the home list (FR-6.5). Renders
/// nothing when no filter is active.
class TagFilterBar extends StatelessWidget {
  final List<String> activeTags;
  final void Function(String tag) onRemove;
  final VoidCallback onClear;

  const TagFilterBar({
    super.key,
    required this.activeTags,
    required this.onRemove,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    if (activeTags.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              children: [
                for (final tag in activeTags)
                  InputChip(
                    label: Text('#$tag'),
                    onDeleted: () => onRemove(tag),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: onClear, child: const Text('Clear')),
        ],
      ),
    );
  }
}

/// Bottom sheet listing every tag; tapping toggles it in the home filter.
Future<void> showTagFilterSheet(
  BuildContext context,
  HomeStateManager stateManager,
) async {
  final tags = await TagDatabase.instance.getAllTags();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => _TagFilterSheet(tags: tags, stateManager: stateManager),
  );
}

class _TagFilterSheet extends StatelessWidget {
  final List<TagUsage> tags;
  final HomeStateManager stateManager;

  const _TagFilterSheet({required this.tags, required this.stateManager});

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No tags yet. Type #tag in a note to create one.'),
        ),
      );
    }
    return SafeArea(
      child: ListenableBuilder(
        listenable: stateManager,
        builder:
            (context, _) => ListView(
              shrinkWrap: true,
              children: [
                for (final usage in tags)
                  CheckboxListTile(
                    value: stateManager.activeTags.contains(usage.tag),
                    onChanged: (_) => stateManager.toggleTagFilter(usage.tag),
                    title: Text('#${usage.tag}'),
                    secondary: Text('${usage.noteCount}'),
                  ),
              ],
            ),
      ),
    );
  }
}
