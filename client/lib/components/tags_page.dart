import 'package:Cephal/components/tag_blocks_page.dart';
import 'package:Cephal/models/tag.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:flutter/material.dart';

/// All tags with their usage (FR-6.4). Nested tags are shown as a tree.
/// Each tag can be renamed or deleted everywhere (FR-6.6).
class TagsPage extends StatefulWidget {
  /// Passed down explicitly: the providers live under `home:`, so a pushed
  /// route cannot look them up.
  final NavigationService navigationService;

  const TagsPage({super.key, required this.navigationService});

  static Future<void> open(
    BuildContext context,
    NavigationService navigationService,
  ) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TagsPage(navigationService: navigationService),
    ),
  );

  @override
  State<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends State<TagsPage> {
  late Future<List<TagUsage>> _tags;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _tags = TagDatabase.instance.getAllTags().then(
      (all) => all..sort((a, b) => a.tag.compareTo(b.tag)),
    );
  }

  void _reload() => setState(_load);

  Future<void> _rename(TagUsage usage) async {
    final controller = TextEditingController(text: usage.tag);
    final newTag = await showDialog<String>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setDialogState) {
              final value = controller.text.trim().toLowerCase().replaceFirst(
                '#',
                '',
              );
              final valid = BlockParser.isValidTag(value);
              return AlertDialog(
                title: Text('Rename #${usage.tag}'),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    prefixText: '#',
                    helperText: 'Nested tags (#${usage.tag}/...) follow',
                    errorText: valid ? null : 'Letters, digits, _ - and /',
                  ),
                  onChanged: (_) => setDialogState(() {}),
                  onSubmitted: (_) {
                    if (valid) Navigator.pop(context, value);
                  },
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed:
                        valid ? () => Navigator.pop(context, value) : null,
                    child: const Text('Rename'),
                  ),
                ],
              );
            },
          ),
    );
    controller.dispose();
    if (newTag == null || newTag == usage.tag) return;

    await TagDatabase.instance.renameTag(usage.tag, newTag);
    _reload();
  }

  Future<void> _delete(TagUsage usage) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('Delete #${usage.tag}?'),
            content: Text(
              'The tag is removed from ${usage.blockCount} '
              '${usage.blockCount == 1 ? 'block' : 'blocks'} '
              '(nested tags included). The words stay as plain text.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    await TagDatabase.instance.deleteTag(usage.tag);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.tertiary;
    return Scaffold(
      appBar: AppBar(title: const Text('Tags')),
      body: FutureBuilder<List<TagUsage>>(
        future: _tags,
        builder: (context, snapshot) {
          final tags = snapshot.data;
          if (tags == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (tags.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No tags yet. Type #idea in a note to create one.'),
              ),
            );
          }
          return ListView.builder(
            itemCount: tags.length,
            itemBuilder: (context, i) {
              final usage = tags[i];
              final parts = usage.tag.split('/');
              return ListTile(
                contentPadding: EdgeInsets.only(
                  left: 16.0 + 20 * (parts.length - 1),
                  right: 4,
                ),
                leading: Icon(Icons.sell_outlined, size: 18, color: color),
                title: Text('#${parts.last}'),
                subtitle: Text(
                  '${usage.noteCount} ${usage.noteCount == 1 ? 'note' : 'notes'}'
                  ' · ${usage.blockCount} '
                  '${usage.blockCount == 1 ? 'block' : 'blocks'}',
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'rename') _rename(usage);
                    if (action == 'delete') _delete(usage);
                  },
                  itemBuilder:
                      (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Rename')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                ),
                onTap: () async {
                  await TagBlocksPage.open(
                    context,
                    usage.tag,
                    widget.navigationService,
                  );
                  _reload();
                },
              );
            },
          );
        },
      ),
    );
  }
}
