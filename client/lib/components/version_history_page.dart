import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/note_versions.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

String _when(BuildContext context, DateTime date) => DateFormat.yMMMd(
  Localizations.localeOf(context).toString(),
).add_Hm().format(date);

/// The earlier versions of a note (FR-2.14), the most recent first.
class VersionHistoryPage extends StatefulWidget {
  const VersionHistoryPage({super.key, required this.noteId});

  final String noteId;

  static Future<void> open(BuildContext context, String noteId) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VersionHistoryPage(noteId: noteId)),
    );
  }

  @override
  State<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends State<VersionHistoryPage> {
  List<NoteVersion>? _versions;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final versions = await NoteVersions.instance.list(widget.noteId);
    if (mounted) setState(() => _versions = versions);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final versions = _versions;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.historyTitle)),
      body:
          versions == null
              ? const Center(child: CircularProgressIndicator())
              : versions.isEmpty
              ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.history, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        l10n.historyEmpty,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.historyEmptyHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              )
              : ListView.separated(
                itemCount: versions.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final v = versions[index];
                  final beforeRestore =
                      v.reason == NoteVersions.reasonBeforeRestore;
                  final beforeReplace =
                      v.reason == NoteVersions.reasonBeforeReplace;
                  final beforeSync = v.reason == NoteVersions.reasonBeforeSync;
                  return ListTile(
                    key: ValueKey('version-${v.id}'),
                    leading: Icon(
                      beforeRestore
                          ? Icons.settings_backup_restore
                          : beforeReplace
                          ? Icons.find_replace
                          : beforeSync
                          ? Icons.sync
                          : Icons.history,
                    ),
                    title: Text(_when(context, v.createdAt)),
                    subtitle: Text(
                      [
                        if (v.title.isNotEmpty) v.title,
                        l10n.historyBlocks(v.blockCount),
                        if (beforeRestore) l10n.historyBeforeRestore,
                        if (beforeReplace) l10n.historyBeforeReplace,
                        if (beforeSync) l10n.historyBeforeSync,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => VersionDiffPage(version: v),
                        ),
                      );
                      // A restore adds a version (the state before it).
                      await _load();
                    },
                  );
                },
              ),
    );
  }
}

/// What a version has that the note does not, and the other way round, with a
/// button to restore it.
class VersionDiffPage extends StatefulWidget {
  const VersionDiffPage({super.key, required this.version});

  final NoteVersion version;

  @override
  State<VersionDiffPage> createState() => _VersionDiffPageState();
}

class _VersionDiffPageState extends State<VersionDiffPage> {
  List<DiffEntry>? _diff;
  bool _showSame = false;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = NoteVersions.instance;
    final diff = NoteVersions.diff(
      await service.blocksOf(widget.version.id),
      await service.currentBlocks(widget.version.noteId),
    );
    if (mounted) setState(() => _diff = diff);
  }

  Future<void> _restore() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final date = _when(context, widget.version.createdAt);
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.historyRestoreConfirmTitle),
            content: Text(l10n.historyRestoreConfirmBody(date)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.historyRestore),
              ),
            ],
          ),
    );
    if (ok != true || !mounted) return;
    setState(() => _restoring = true);
    try {
      await NoteVersions.instance.restore(widget.version.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.historyRestored(date))),
      );
      // Back to the history, and to the note (which reloads itself).
      navigator.pop();
      navigator.pop();
    } catch (e) {
      debugPrint('Restore of a version failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.historyFailed)));
      if (mounted) setState(() => _restoring = false);
    }
  }

  String _text(VersionBlock b) {
    if (b.type.isAttachment) {
      return b.text.split('/').last;
    }
    if (b.type.isSecret) return AppLocalizations.of(context).secretCard;
    return b.text;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final diff = _diff;
    final changes = diff?.where((e) => e.kind != DiffKind.same).length ?? 0;
    final hidden = diff == null || _showSame ? 0 : diff.length - changes;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.historyVersionOf(_when(context, widget.version.createdAt)),
        ),
      ),
      body:
          diff == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                children: [
                  if (changes == 0)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        l10n.historyNoChange,
                        key: const ValueKey('history-no-change'),
                      ),
                    ),
                  SwitchListTile(
                    key: const ValueKey('history-show-same'),
                    dense: true,
                    title: Text(l10n.historyShowSame),
                    value: _showSame,
                    onChanged: (v) => setState(() => _showSame = v),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        for (final e in diff)
                          if (_showSame || e.kind != DiffKind.same)
                            _entry(context, e, l10n, scheme),
                        if (hidden > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              l10n.historyHiddenSame(hidden),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                        key: const ValueKey('history-restore'),
                        icon: const Icon(Icons.restore),
                        label: Text(l10n.historyRestore),
                        onPressed: changes == 0 || _restoring ? null : _restore,
                      ),
                    ),
                  ),
                ],
              ),
    );
  }

  Widget _entry(
    BuildContext context,
    DiffEntry e,
    AppLocalizations l10n,
    ColorScheme scheme,
  ) {
    final (color, label) = switch (e.kind) {
      DiffKind.same => (scheme.outlineVariant, null),
      DiffKind.changed => (scheme.tertiary, l10n.historyChanged),
      DiffKind.onlyInVersion => (scheme.primary, l10n.historyComesBack),
      DiffKind.onlyNow => (scheme.error, l10n.historyRemoved),
    };
    final style = Theme.of(context).textTheme.bodyMedium;
    final dim = e.kind == DiffKind.same;
    Widget line(String? prefix, String text, {bool strike = false}) =>
        Text.rich(
          TextSpan(
            children: [
              if (prefix != null)
                TextSpan(
                  text: '$prefix  ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              TextSpan(
                text: text.isEmpty ? '…' : text,
                style: TextStyle(
                  decoration: strike ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          style: dim ? style?.copyWith(color: scheme.outline) : style,
        );

    return Container(
      key: ValueKey('diff-${e.kind.name}-${(e.version ?? e.current)!.id}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: color, width: 4)),
        color: color.withValues(alpha: dim ? 0.04 : 0.10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                label,
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: color),
              ),
            ),
          switch (e.kind) {
            DiffKind.changed => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(l10n.historyThen, _text(e.version!)),
                const SizedBox(height: 2),
                line(l10n.historyNow, _text(e.current!), strike: true),
              ],
            ),
            DiffKind.onlyNow => line(null, _text(e.current!), strike: true),
            _ => line(null, _text(e.version!)),
          },
        ],
      ),
    );
  }
}
