import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/semantic/semantic_index.dart';

import 'package:material_ui/material_ui.dart';

/// The semantic search settings (FR-7.8, FR-7.13): on or off, the model
/// download (asked first, with its size), and how far the index is.
class SemanticSettings extends StatefulWidget {
  const SemanticSettings({super.key, this.index, this.showTitle = true});

  final SemanticIndex? index;

  /// False inside the settings page, whose section already says it.
  final bool showTitle;

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const SafeArea(child: SemanticSettings()),
  );

  @override
  State<SemanticSettings> createState() => _SemanticSettingsState();
}

class _SemanticSettingsState extends State<SemanticSettings> {
  SemanticIndex get _index => widget.index ?? SemanticIndex.instance;

  /// Bytes received while the model downloads; null when not downloading.
  double? _download;
  bool _busy = false;
  bool _modelInstalled = false;
  ({int passages, int notes})? _counts;

  static String get _megabytes =>
      (ModelStore.downloadBytes / 1000000).toStringAsFixed(0);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final installed = await _index.store.isInstalled();
    final counts = _index.enabled ? await _index.counts() : null;
    if (!mounted) return;
    setState(() {
      _modelInstalled = installed;
      _counts = counts;
    });
  }

  Future<void> _turnOn() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!_modelInstalled) {
      final ok = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: Text(l10n.semanticDownloadTitle),
              content: Text(
                l10n.semanticDownloadBody(_megabytes, ModelStore.host),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey('semantic-download'),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(l10n.semanticDownloadAction),
                ),
              ],
            ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _download = _modelInstalled ? null : 0;
    });
    try {
      await _index.enable(
        onProgress: (received, total) {
          if (mounted) setState(() => _download = received / total);
        },
      );
    } on ModelDownloadException catch (e) {
      debugPrint('Model download failed: $e');
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.semanticDownloadFailed)),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _download = null;
        });
      }
    }
    await _refresh();
  }

  Future<void> _turnOff({bool deleteModel = false}) async {
    setState(() => _busy = true);
    await _index.disable(deleteModel: deleteModel);
    if (mounted) setState(() => _busy = false);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _index,
      builder: (context, _) {
        final progress = _index.progress;
        final download = _download;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showTitle)
                Text(l10n.semanticTitle, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(l10n.semanticExplain, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              SwitchListTile(
                key: const ValueKey('semantic-switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.semanticSwitch),
                value: _index.enabled,
                onChanged: _busy ? null : (on) => on ? _turnOn() : _turnOff(),
              ),
              if (download != null) ...[
                Text(
                  l10n.semanticDownloading((download * 100).round()),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: download),
              ] else if (_index.enabled && progress.running) ...[
                Text(
                  l10n.semanticIndexing(progress.done, progress.total),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value:
                      progress.total == 0
                          ? null
                          : progress.done / progress.total,
                ),
              ] else if (_index.enabled && _counts != null)
                Text(
                  l10n.semanticReady(_counts!.passages, _counts!.notes),
                  style: theme.textTheme.bodySmall,
                )
              else if (!_index.enabled) ...[
                if (_index.modelChanged)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      l10n.semanticModelChanged(_megabytes),
                      key: const ValueKey('semantic-model-changed'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                Text(l10n.semanticOffBody, style: theme.textTheme.bodySmall),
                if (_modelInstalled)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed:
                          _busy ? null : () => _turnOff(deleteModel: true),
                      child: Text(l10n.semanticDeleteModel(_megabytes)),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
