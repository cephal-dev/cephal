import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/voice/transcriber.dart';

import 'package:material_ui/material_ui.dart';

/// The speech model of the voice notes (FR-9.7): the choice between the
/// fast and the accurate one (one on the device at a time), whether it is
/// there, its download (asked first, with its size) and its removal.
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

  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  SpeechModel get _chosen => SpeechModelChoice.chosen;

  /// The models on the device; null until read.
  Set<SpeechModel>? _installed;

  /// The model downloading, and the share received; null when none is.
  SpeechModel? _downloading;
  double? _download;
  bool _busy = false;
  bool _failed = false;

  static String _megabytes(SpeechModel model) =>
      (Transcriber.of(model).downloadBytes / 1000000).toStringAsFixed(0);

  String _name(AppLocalizations l10n, SpeechModel model) => switch (model) {
    SpeechModel.fast => l10n.voiceModelFast,
    SpeechModel.accurate => l10n.voiceModelAccurate,
  };

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final installed = {
      for (final m in SpeechModel.values)
        if (await Transcriber.of(m).isReady()) m,
    };
    if (mounted) setState(() => _installed = installed);
  }

  /// A model chosen in the list. While the chosen one is on the device,
  /// another one is downloaded first, and taken once it is there: voice
  /// notes are never left without a model.
  Future<void> _choose(SpeechModel model) async {
    if (model == _chosen || _busy) return;
    final installed = _installed ?? const {};
    if (installed.contains(_chosen) && !installed.contains(model)) {
      await _downloadModel(model);
      return;
    }
    await SpeechModelChoice.choose(model);
    await _deleteOthers();
    await _refresh();
  }

  /// Removes the models other than the one chosen: one at a time.
  Future<void> _deleteOthers() async {
    for (final m in SpeechModel.values) {
      if (m != _chosen) await Transcriber.of(m).delete();
    }
  }

  /// Downloads [model] (the one chosen when null), asked first, then makes
  /// it the one chosen.
  Future<void> _downloadModel([SpeechModel? model]) async {
    final target = model ?? _chosen;
    final l10n = AppLocalizations.of(context);
    final size = _megabytes(target);
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(l10n.voiceModelDownloadTitle),
            content: Text(
              target == _chosen
                  ? l10n.voiceDownloadAsk(size)
                  : l10n.voiceModelSwitchAsk(
                    _name(l10n, target).toLowerCase(),
                    size,
                  ),
            ),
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
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
      _downloading = target;
      _download = 0;
    });
    var done = false;
    try {
      await Transcriber.of(target).download(
        onProgress: (received, total) {
          if (mounted && total > 0)
            setState(() => _download = received / total);
        },
      );
      done = true;
    } on ModelDownloadException catch (e) {
      debugPrint('Speech model download failed: $e');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloading = null;
          _download = null;
        });
      }
    }
    if (done) {
      await SpeechModelChoice.choose(target);
      await _deleteOthers();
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
    final downloading = _downloading;
    final chosenHere = installed?.contains(_chosen) ?? false;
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
          Text(l10n.voiceModelChoice, style: theme.textTheme.titleSmall),
          RadioGroup<SpeechModel>(
            groupValue: downloading ?? _chosen,
            onChanged: (m) {
              if (m != null) _choose(m);
            },
            child: Column(
              children: [
                for (final m in SpeechModel.values)
                  RadioListTile<SpeechModel>(
                    key: ValueKey('voice-model-${m.name}'),
                    value: m,
                    enabled: !_busy,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_name(l10n, m)),
                    subtitle: Text(switch (m) {
                      SpeechModel.fast => l10n.voiceModelFastDetail(
                        _megabytes(m),
                      ),
                      SpeechModel.accurate => l10n.voiceModelAccurateDetail(
                        _megabytes(m),
                      ),
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (installed == null)
            const LinearProgressIndicator()
          else if (download != null) ...[
            Text(
              l10n.voiceModelDownloading((download * 100).round()),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: download),
          ] else if (chosenHere) ...[
            Text(
              l10n.voiceModelInstalled(_megabytes(_chosen)),
              key: const ValueKey('voice-model-state'),
              style: theme.textTheme.bodySmall,
            ),
            if (_failed) ...[
              const SizedBox(height: 6),
              Text(
                l10n.voiceDownloadFailed,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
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
            if (_failed) ...[
              const SizedBox(height: 6),
              Text(
                l10n.voiceDownloadFailed,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('voice-model-download'),
              onPressed: _busy ? null : _downloadModel,
              icon: const Icon(Icons.download),
              label: Text(l10n.voiceModelDownloadAction(_megabytes(_chosen))),
            ),
          ],
        ],
      ),
    );
  }
}
