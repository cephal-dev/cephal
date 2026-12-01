import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The outline of a note (FR-4.13): its headings, indented by level, the one
/// being read highlighted. A side panel on wide windows, a sheet on phones.
class NoteOutlinePanel extends StatelessWidget {
  const NoteOutlinePanel({
    super.key,
    required this.outline,
    required this.onSelect,
    this.showTitle = true,
  });

  /// Windows at least this wide show the outline beside the note.
  static const sideMinWidth = 1000.0;

  static const width = 240.0;

  final NoteOutline outline;
  final void Function(String blockId) onSelect;
  final bool showTitle;

  /// Shows the outline in a sheet; tapping a heading closes it first.
  static Future<void> showSheet(
    BuildContext context, {
    required NoteOutline outline,
    required void Function(String blockId) onSelect,
  }) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder:
        (sheet) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
          ),
          child: SafeArea(
            child: NoteOutlinePanel(
              outline: outline,
              onSelect: (id) {
                Navigator.pop(sheet);
                onSelect(id);
              },
            ),
          ),
        ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: outline,
      builder: (context, _) {
        final headings = outline.headings;
        return ListView(
          key: const ValueKey('note-outline'),
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (showTitle)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  AppLocalizations.of(context).outlineTitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final h in headings)
              _HeadingRow(
                heading: h,
                current: h.blockId == outline.currentId,
                onTap: () => onSelect(h.blockId),
              ),
          ],
        );
      },
    );
  }
}

class _HeadingRow extends StatelessWidget {
  const _HeadingRow({
    required this.heading,
    required this.current,
    required this.onTap,
  });

  final OutlineHeading heading;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base =
        heading.level == 1
            ? theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)
            : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: current ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey('outline-${heading.blockId}'),
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              8.0 + (heading.level - 1) * 14,
              6,
              8,
              6,
            ),
            child: Text(
              heading.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: base?.copyWith(
                color: current ? scheme.onSecondaryContainer : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
