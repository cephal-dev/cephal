import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The outline of a note (FR-4.13): its headings, indented by level, the one
/// being read highlighted. A side panel on wide windows, a sheet on phones.
///
/// It scrolls with the note: the heading being read stays in sight, near the
/// middle when there is more above and below.
class NoteOutlinePanel extends StatefulWidget {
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
  State<NoteOutlinePanel> createState() => _NoteOutlinePanelState();
}

class _NoteOutlinePanelState extends State<NoteOutlinePanel> {
  final _scroll = ScrollController();

  /// The row of each heading, by its block.
  final _rows = <String, GlobalKey>{};
  String? _followed;

  @override
  void initState() {
    super.initState();
    widget.outline.addListener(_follow);
    _follow(jump: true);
  }

  @override
  void didUpdateWidget(NoteOutlinePanel old) {
    super.didUpdateWidget(old);
    if (old.outline == widget.outline) return;
    old.outline.removeListener(_follow);
    widget.outline.addListener(_follow);
    _follow(jump: true);
  }

  @override
  void dispose() {
    widget.outline.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the heading being read to the middle, only when it is another
  /// one: the user may be looking further down the outline meanwhile.
  void _follow({bool jump = false}) {
    final current = widget.outline.currentId;
    if (current == _followed && !jump) return;
    _followed = current;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      const time = Duration(milliseconds: 180);
      final row = _rows[current]?.currentContext?.findRenderObject();
      if (row != null) {
        _scroll.position.ensureVisible(
          row,
          alignment: 0.45,
          duration: jump ? Duration.zero : time,
          curve: Curves.easeOut,
        );
      } else if (_scroll.offset > 0) {
        // Above the first heading.
        jump
            ? _scroll.jumpTo(0)
            : _scroll.animateTo(0, duration: time, curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = widget.outline;
    return ListenableBuilder(
      listenable: outline,
      builder:
          (context, _) => SingleChildScrollView(
            key: const ValueKey('note-outline'),
            controller: _scroll,
            padding: const EdgeInsets.symmetric(vertical: 8),
            // Every row is there: the one to bring in sight has a place.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.showTitle)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Text(
                      AppLocalizations.of(context).outlineTitle,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (final h in outline.headings)
                  KeyedSubtree(
                    key: _rows[h.blockId] ??= GlobalKey(),
                    child: _HeadingRow(
                      heading: h,
                      current: h.blockId == outline.currentId,
                      onTap: () => widget.onSelect(h.blockId),
                    ),
                  ),
              ],
            ),
          ),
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
