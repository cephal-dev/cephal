import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/voice/transcription_queue.dart';
import 'package:material_ui/material_ui.dart';

/// Under a recording with no text (FR-9.7): "Transcribe", in the place where
/// "Transcript" stands once there is one; while the text is being written,
/// how far it is and "Cancel"; after a try that gave nothing, why.
class TranscribeRow extends StatelessWidget {
  const TranscribeRow({
    super.key,
    required this.blockId,
    required this.reference,
    required this.onTranscribe,
    required this.style,
  });

  final String blockId;
  final String reference;
  final VoidCallback onTranscribe;
  final ButtonStyle style;

  @override
  Widget build(BuildContext context) => AttachmentPresence(
    reference: reference,
    builder:
        (context, state) =>
            state == AttachmentState.here
                ? ListenableBuilder(
                  listenable: TranscriptionQueue.instance,
                  builder: (context, _) => _row(context),
                )
                : const SizedBox.shrink(),
  );

  Widget _row(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final queue = TranscriptionQueue.instance;
    if (queue.jobOf(blockId) case final job?) {
      final label = switch (job.phase) {
        TranscriptionPhase.waiting => l10n.transcribeWaiting,
        TranscriptionPhase.downloading => l10n.voiceDownloading,
        TranscriptionPhase.transcribing => l10n.voiceTranscribing,
      };
      final progress = job.progress;
      return Row(
        key: ValueKey('transcribing-$blockId'),
        children: [
          const SizedBox(width: 10),
          SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2, value: progress),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              progress == null ? label : '$label ${(progress * 100).round()} %',
              style: theme.textTheme.labelLarge?.copyWith(color: quiet),
            ),
          ),
          TextButton(
            key: ValueKey('transcribe-cancel-$blockId'),
            onPressed: () => queue.cancel(blockId),
            style: style,
            child: Text(l10n.cancel),
          ),
        ],
      );
    }
    final problem = queue.problemOf(blockId);
    final button = TextButton.icon(
      key: ValueKey('transcribe-$blockId'),
      onPressed: onTranscribe,
      icon: const Icon(Icons.notes, size: 18),
      label: Text(problem == null ? l10n.transcribe : l10n.voiceRetry),
      style: style,
    );
    if (problem == null) return button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 10, top: 4),
          child: Text(
            switch (problem.$1) {
              TranscriptionProblem.download => l10n.voiceDownloadFailed,
              TranscriptionProblem.nothingHeard => l10n.transcribeNothingHeard,
              TranscriptionProblem.failed =>
                '${l10n.voiceTranscriptionFailed} ${problem.$2 ?? ''}',
            },
            key: ValueKey('transcribe-problem-$blockId'),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: quiet),
          ),
        ),
        button,
      ],
    );
  }
}
