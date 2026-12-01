import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

/// Files dropped on a note from the desktop are attached to it (FR-9.12):
/// [onFiles] gets their paths. While files are dragged over, the note is
/// outlined with a hint. Only on desktop, and only while the note's page is
/// the one in front (the home screen has its own drop target below).
class FileDropArea extends StatelessWidget {
  const FileDropArea({super.key, required this.onFiles, required this.child});

  final void Function(List<String> paths) onFiles;
  final Widget child;

  static final bool _desktop =
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  @override
  Widget build(BuildContext context) {
    if (!_desktop) return child;
    return _FileDropTarget(onFiles: onFiles, child: child);
  }
}

class _FileDropTarget extends StatefulWidget {
  const _FileDropTarget({required this.onFiles, required this.child});

  final void Function(List<String> paths) onFiles;
  final Widget child;

  @override
  State<_FileDropTarget> createState() => _FileDropTargetState();
}

class _FileDropTargetState extends State<_FileDropTarget> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DropTarget(
      enable: ModalRoute.of(context)?.isCurrent ?? true,
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (details) {
        setState(() => _over = false);
        final paths = [
          for (final file in details.files)
            if (file.path.isNotEmpty && FileSystemEntity.isFileSync(file.path))
              file.path,
        ];
        if (paths.isNotEmpty) widget.onFiles(paths);
      },
      child: Stack(
        children: [
          widget.child,
          if (_over)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  key: const ValueKey('file-drop-hint'),
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.25),
                    border: Border.all(color: scheme.primary, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.attach_file, color: scheme.primary),
                        const SizedBox(width: 8),
                        Text(AppLocalizations.of(context).fileDropHere),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
