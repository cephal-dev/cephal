import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/voice/transcriber.dart';

import 'package:material_ui/material_ui.dart';

/// The speech model of the voice notes (FR-9.7): whether it is on the
/// device, its download (asked first, with its size) and its removal.
class VoiceSettings extends StatefulWidget {
  const VoiceSettings({super.key, this.showTitle = true});

  /// False inside the settings page, whose section already says it.
  final bool showTitle;

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const SafeArea(child: VoiceSettings()),
  );

  static String get _megabytes =>
      (Transcriber.current.downloadBytes / 1000000).toStringAsFixed(0);

  /// Asks before the speech model is downloaded, with its size.
  static Future<bool> confirmDownload(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder:
              (ctx) => AlertDialog(
                title: Text(l10n.voiceModelDownloadTitle),
                content: Text(l10n.voiceDownloadAsk(_megabytes)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    key: const ValueKey('voice-model-confirm'),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(l10n.voiceDownload),
                  ),
                ],
              ),
        ) ??
        false;
  }

  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  /// Whether the model is on the device; null until read.
  bool? _installed;

  /// The share received while the model downloads; null when it does not.
  double? _download;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final installed = await Transcriber.current.isReady();
    if (mounted) setState(() => _installed = installed);
  }

  /// Downloads the model, asked first.
  Future<void> _downloadModel() async {
    if (!await VoiceSettings.confirmDownload(context) || !mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
      _download = 0;
    });
    try {
      await Transcriber.current.download(
        onProgress: (received, total) {
          if (mounted && total > 0)
            setState(() => _download = received / total);
        },
      );
    } on ModelDownloadException catch (e) {
      debugPrint('Speech model download failed: $e');
      if (mounted) setState(() => _failed = true);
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

  Future<void> _deleteModel() async {
    setState(() => _busy = true);
    await Transcriber.current.delete();
    if (mounted) setState(() => _busy = false);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final installed = _installed;
    final download = _download;
    final failed = [
      if (_failed) ...[
        const SizedBox(height: 6),
        Text(
          l10n.voiceDownloadFailed,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showTitle)
            Text(l10n.voiceModelTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(l10n.voiceModelExplain, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          if (installed == null)
            const LinearProgressIndicator()
          else if (download != null) ...[
            Text(
              l10n.voiceModelDownloading((download * 100).round()),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: download),
          ] else if (installed) ...[
            Text(
              l10n.voiceModelInstalled(VoiceSettings._megabytes),
              key: const ValueKey('voice-model-state'),
              style: theme.textTheme.bodySmall,
            ),
            ...failed,
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('voice-model-delete'),
              onPressed: _busy ? null : _deleteModel,
              icon: const Icon(Icons.delete_outline),
              label: Text(l10n.voiceModelDelete),
            ),
          ] else ...[
            Text(
              l10n.voiceModelMissing,
              key: const ValueKey('voice-model-state'),
              style: theme.textTheme.bodySmall,
            ),
            ...failed,
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('voice-model-download'),
              onPressed: _busy ? null : _downloadModel,
              icon: const Icon(Icons.download),
              label: Text(l10n.voiceModelDownloadAction(VoiceSettings._megabytes)),
            ),
          ],
        ],
      ),
    );
  }
}
