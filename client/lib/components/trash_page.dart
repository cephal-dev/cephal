import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/trash_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

/// The trash (FR-2.13): what was deleted in the last 30 days, with a way to
/// bring each item back, erase it, or empty the whole trash.
class TrashPage extends StatefulWidget {
  const TrashPage({super.key, this.onChanged});

  /// Called when something came back, so the home list can refresh.
  final VoidCallback? onChanged;

  static Future<void> open(BuildContext context, HomeStateManager state) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TrashPage(onChanged: state.refreshCurrentView),
      ),
    );
  }

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<TrashItem>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // What has expired is gone when the trash is opened, not only at startup.
    await TrashService.instance.purgeExpired();
    final items = await TrashService.instance.list();
    if (mounted) setState(() => _items = items);
  }

  IconData _icon(BlockType type) => switch (type) {
    BlockType.folder => Icons.folder_outlined,
    BlockType.note => Icons.description_outlined,
    BlockType.image => Icons.image_outlined,
    BlockType.document => Icons.picture_as_pdf_outlined,
    BlockType.file => Icons.insert_drive_file_outlined,
    BlockType.audio => Icons.mic_none,
    BlockType.webbookmark => Icons.link,
    _ => Icons.notes,
  };

  Future<void> _restore(TrashItem item) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final restored = await TrashService.instance.restore(item.id);
      widget.onChanged?.call();
      final message =
          restored.inNewNote
              ? l10n.trashRestoredInNewNote('Restored blocks')
              : restored.renamed.isNotEmpty
              ? l10n.trashRestoredRenamed(restored.renamed.first.$2)
              : l10n.trashRestored(item.title);
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      debugPrint('Restore failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.trashFailed)));
    }
    await _load();
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
    );
    return ok == true;
  }

  Future<void> _purge(TrashItem item) async {
    final l10n = AppLocalizations.of(context);
    final title = item.title.isEmpty ? l10n.untitled : item.title;
    if (!await _confirm(
      l10n.trashPurgeConfirmTitle(title),
      l10n.trashPurgeConfirmBody,
      l10n.trashDeleteForever,
    )) {
      return;
    }
    await TrashService.instance.purge(item.id);
    await _load();
  }

  Future<void> _emptyAll() async {
    final l10n = AppLocalizations.of(context);
    final count = _items?.length ?? 0;
    if (count == 0) return;
    if (!await _confirm(
      l10n.trashEmptyConfirmTitle,
      l10n.trashEmptyConfirmBody(count),
      l10n.trashEmptyAction,
    )) {
      return;
    }
    await TrashService.instance.empty();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final items = _items;
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.yMMMd(locale);
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.trashTitle),
        actions: [
          IconButton(
            key: const ValueKey('empty-trash'),
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: l10n.trashEmptyAction,
            onPressed: items == null || items.isEmpty ? null : _emptyAll,
          ),
        ],
      ),
      body:
          items == null
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.delete_outline, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        l10n.trashEmpty,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.trashEmptyHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              )
              : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final left = item.expiresAt.difference(now);
                  final days = left.isNegative ? 0 : (left.inHours / 24).ceil();
                  final place =
                      item.place.isEmpty ? l10n.trashHome : item.place;
                  final blocks =
                      item.blockCount > 1
                          ? ' · ${l10n.trashBlockCount(item.blockCount)}'
                          : '';
                  return ListTile(
                    key: ValueKey('trash-${item.id}'),
                    leading: Icon(_icon(item.type)),
                    title: Text(
                      item.title.isEmpty ? l10n.untitled : item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '$place$blocks\n'
                      '${l10n.trashDeletedOn(date.format(item.deletedAt))}'
                      ' · ${l10n.trashErasedIn(days)}',
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('restore-${item.id}'),
                          icon: const Icon(Icons.restore_from_trash_outlined),
                          tooltip: l10n.trashRestore,
                          onPressed: () => _restore(item),
                        ),
                        IconButton(
                          key: ValueKey('purge-${item.id}'),
                          icon: const Icon(Icons.delete_forever_outlined),
                          tooltip: l10n.trashDeleteForever,
                          onPressed: () => _purge(item),
                        ),
                      ],
                    ),
                  );
                },
              ),
    );
  }
}
