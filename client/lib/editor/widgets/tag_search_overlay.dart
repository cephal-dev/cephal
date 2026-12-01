import 'package:Cephal/services/database/tag_database.dart';

import 'package:material_ui/material_ui.dart';

/// Autocomplete overlay shown while typing `#` in a block (FR-6.1).
/// Lists existing tags starting with [query]; selecting one completes it.
/// A tag that does not exist yet is simply what the user typed, so there is
/// nothing to create here.
class TagSearchOverlay extends StatefulWidget {
  final String query;
  final void Function(String tag) onSelect;

  const TagSearchOverlay({
    super.key,
    required this.query,
    required this.onSelect,
  });

  @override
  State<TagSearchOverlay> createState() => _TagSearchOverlayState();
}

class _TagSearchOverlayState extends State<TagSearchOverlay> {
  List<String> _tags = [];

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void didUpdateWidget(TagSearchOverlay old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _search();
  }

  Future<void> _search() async {
    final query = widget.query;
    final tags = await TagDatabase.instance.searchTags(query);
    // Ignore a stale answer if the user kept typing meanwhile.
    if (mounted && query == widget.query) setState(() => _tags = tags);
  }

  @override
  Widget build(BuildContext context) {
    if (_tags.isEmpty) return const SizedBox.shrink();

    final color = Theme.of(context).colorScheme.tertiary;
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280, maxHeight: 240),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _tags.length,
            itemBuilder:
                (context, i) => ListTile(
                  dense: true,
                  leading: Icon(Icons.sell_outlined, size: 18, color: color),
                  title: Text('#${_tags[i]}'),
                  onTap: () => widget.onSelect(_tags[i]),
                ),
          ),
        ),
      ),
    );
  }
}
