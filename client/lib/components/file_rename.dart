import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:material_ui/material_ui.dart';

/// Renaming an image, a PDF or a file (#251): the name is the one shown,
/// the stored file keeps its own ([FileNames]).
class FileRename {
  FileRename._();

  /// Asks for a new name for the media block [blockId] and saves it. The
  /// new name, or null when nothing changed.
  static Future<String?> ask(
    BuildContext context, {
    required String blockId,
    required String reference,
  }) async {
    final current = FileNames.instance.of(blockId, reference);
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => RenameFileDialog(name: current),
    );
    if (picked == null || picked == current) return null;
    await FileNames.instance.rename(blockId, reference, picked);
    return picked;
  }
}

/// The name without its extension, selected, the keyboard up; the
/// extension shown after it, out of reach. Enter renames.
class RenameFileDialog extends StatefulWidget {
  const RenameFileDialog({super.key, required this.name});

  final String name;

  @override
  State<RenameFileDialog> createState() => _RenameFileDialogState();
}

class _RenameFileDialogState extends State<RenameFileDialog> {
  late final String _extension = FileNames.extensionOf(widget.name);
  late final TextEditingController _field;

  @override
  void initState() {
    super.initState();
    final base = FileNames.baseOf(widget.name);
    _field = TextEditingController(text: base)
      ..selection = TextSelection(baseOffset: 0, extentOffset: base.length);
    _field.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  bool get _valid => _field.text.trim().isNotEmpty;

  void _done() {
    if (!_valid) return;
    Navigator.pop(context, FileNames.withExtension(_field.text, _extension));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.renameFile),
      content: TextField(
        key: const ValueKey('rename-file-field'),
        controller: _field,
        autofocus: true,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          suffixText: _extension.isEmpty ? null : _extension,
          suffixStyle: TextStyle(color: scheme.onSurfaceVariant),
        ),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('rename-file-ok'),
          onPressed: _valid ? _done : null,
          child: Text(l10n.rename),
        ),
      ],
    );
  }
}

/// The name of a media block in the bar of its viewer, with a pencil: a tap
/// renames it, as a note is renamed by its title.
class EditableFileTitle extends StatelessWidget {
  const EditableFileTitle({
    super.key,
    required this.blockId,
    required this.reference,
  });

  final String blockId;
  final String reference;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: FileNames.instance,
      builder: (context, _) {
        final name = FileNames.instance.of(blockId, reference);
        return Tooltip(
          message: l10n.renameFile,
          child: InkWell(
            key: const ValueKey('file-title'),
            borderRadius: BorderRadius.circular(8),
            onTap:
                () => FileRename.ask(
                  context,
                  blockId: blockId,
                  reference: reference,
                ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
