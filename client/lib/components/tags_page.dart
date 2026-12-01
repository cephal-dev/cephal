import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/tag_blocks_page.dart';
import 'package:Cephal/models/tag.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:material_ui/material_ui.dart';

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
                title: Text(AppLocalizations.of(context).renameTag(usage.tag)),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    prefixText: '#',
                    helperText: AppLocalizations.of(
                      context,
                    ).nestedTagsFollow(usage.tag),
                    errorText:
                        valid ? null : AppLocalizations.of(context).invalidTag,
                  ),
                  onChanged: (_) => setDialogState(() {}),
                  onSubmitted: (_) {
                    if (valid) Navigator.pop(context, value);
                  },
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(AppLocalizations.of(context).cancel),
                  ),
                  FilledButton(
                    onPressed:
                        valid ? () => Navigator.pop(context, value) : null,
                    child: Text(AppLocalizations.of(context).rename),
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
            title: Text(AppLocalizations.of(context).deleteTagTitle(usage.tag)),
            content: Text(
              AppLocalizations.of(context).deleteTagBody(usage.blockCount),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).delete),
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
      appBar: AppBar(title: Text(AppLocalizations.of(context).tags)),
      body: FutureBuilder<List<TagUsage>>(
        future: _tags,
        builder: (context, snapshot) {
          final tags = snapshot.data;
          if (tags == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (tags.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(AppLocalizations.of(context).noTagsYet),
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
                      (_) => [
                        PopupMenuItem(
                          value: 'rename',
                          child: Text(AppLocalizations.of(context).rename),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(AppLocalizations.of(context).delete),
                        ),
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
