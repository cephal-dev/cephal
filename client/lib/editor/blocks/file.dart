import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:Cephal/services/media_indexer.dart';

import 'package:material_ui/material_ui.dart';

/// A file block (FR-9.12): the icon of its kind, its name and size; a tap
/// opens it with the system's app, a button saves a copy elsewhere.
Widget buildFile(EditorBlock editorBlock, BuildContext context) {
  final reference = editorBlock.node.blockContent.content ?? '';
  return AttachmentPresence(
    reference: reference,
    builder:
        (context, state) => FileCard(
          key: ValueKey('file-${editorBlock.node.id}'),
          blockId: editorBlock.node.id,
          reference: reference,
          state: state,
          onRemove:
              editorBlock.onRemove == null
                  ? null
                  : () => editorBlock.onRemove!(editorBlock),
          // Only a text file's text can be put in the note.
          onInsertText:
              editorBlock.onInsertText == null ||
                      !MediaIndexer.isPlainText(reference)
                  ? null
                  : () => editorBlock.onInsertText!(editorBlock),
        ),
  );
}

/// The card of a file: in a note, and in the home list for a file at the
/// home level.
class FileCard extends StatefulWidget {
  const FileCard({
    super.key,
    required this.reference,
    required this.state,
    this.blockId,
    this.onRemove,
    this.onInsertText,
  });

  /// Its block: given, the name the user gave the file is shown (#251).
  final String? blockId;
  final String reference;
  final AttachmentState state;
  final VoidCallback? onRemove;
  final VoidCallback? onInsertText;

  @override
  State<FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<FileCard> {
  late Future<int?> _size;

  @override
  void initState() {
    super.initState();
    _size = FileAttachment.sizeOf(widget.reference);
  }

  @override
  void didUpdateWidget(FileCard old) {
    super.didUpdateWidget(old);
    if (old.reference != widget.reference || old.state != widget.state) {
      _size = FileAttachment.sizeOf(widget.reference);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reference = widget.reference;
    final state = widget.state;
    final onRemove = widget.onRemove;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = FileAttachment.nameOf(reference);
    final here = state == AttachmentState.here;

    final subtitle = switch (state) {
      AttachmentState.waiting => Text(
        l10n.attachmentWaitingForSync,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      AttachmentState.missing => Text(
        l10n.attachmentMissing,
        style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
      ),
      AttachmentState.here => FutureBuilder<int?>(
        future: _size,
        builder: (context, snapshot) {
          final size = snapshot.data;
          return Text(
            [
              if (size != null) FileAttachment.formatSize(l10n, size),
              l10n.tapToOpen,
            ].join(' · '),
            key: const ValueKey('file-subtitle'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          );
        },
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: here ? () => FileAttachment.open(context, reference) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    FileAttachment.iconOf(name),
                    color: scheme.onTertiaryContainer,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListenableBuilder(
                        listenable: FileNames.instance,
                        builder:
                            (context, _) => Text(
                              widget.blockId == null
                                  ? name
                                  : FileNames.instance.of(
                                    widget.blockId!,
                                    reference,
                                  ),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                      ),
                      const SizedBox(height: 2),
                      subtitle,
                    ],
                  ),
                ),
                if (state == AttachmentState.waiting)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.cloud_sync_outlined),
                  ),
                if (here)
                  IconButton(
                    key: const ValueKey('file-save-copy'),
                    icon: const Icon(Icons.download_outlined, size: 20),
                    tooltip: l10n.fileSaveCopy,
                    onPressed:
                        () => FileAttachment.saveCopy(context, reference),
                  ),
                if (widget.onInsertText case final insert? when here)
                  IconButton(
                    key: const ValueKey('media-insert-text'),
                    icon: const Icon(Icons.notes, size: 20),
                    tooltip: l10n.mediaInsertText,
                    onPressed: insert,
                  ),
                if (onRemove != null)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: l10n.remove,
                    onPressed: onRemove,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
