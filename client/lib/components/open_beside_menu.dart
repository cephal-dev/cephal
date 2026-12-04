import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A right click on [child] offers "Open" and "Open beside" (FR-4.12), on
/// windows wide enough for two notes, and "Move to…" (FR-4.3) when
/// [onMove] is given. Nothing to offer: no menu.
class OpenBesideMenu extends StatelessWidget {
  const OpenBesideMenu({
    super.key,
    required this.onOpen,
    required this.onOpenBeside,
    required this.child,
    this.onMove,
  });

  final VoidCallback onOpen;
  final VoidCallback? onOpenBeside;
  final VoidCallback? onMove;
  final Widget child;

  bool _beside(BuildContext context) =>
      onOpenBeside != null && NotePanes.fits(context);

  Future<void> _show(BuildContext context, Offset global) async {
    final l10n = AppLocalizations.of(context);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(global);
    final beside = _beside(context);
    final picked = await showMenu<_Choice>(
      context: context,
      position: RelativeRect.fromLTRB(
        local.dx,
        local.dy,
        overlay.size.width - local.dx,
        overlay.size.height - local.dy,
      ),
      items: [
        if (beside) ...[
          PopupMenuItem(value: _Choice.open, child: Text(l10n.linkPreviewOpen)),
          PopupMenuItem(
            key: const ValueKey('menu-open-beside'),
            value: _Choice.beside,
            child: Text(l10n.openBeside),
          ),
        ],
        if (onMove != null)
          PopupMenuItem(
            key: const ValueKey('menu-move'),
            value: _Choice.move,
            child: Text(l10n.moveTo),
          ),
      ],
    );
    switch (picked) {
      case _Choice.open:
        onOpen();
      case _Choice.beside:
        onOpenBeside?.call();
      case _Choice.move:
        onMove?.call();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_beside(context) && onMove == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => _show(context, d.globalPosition),
      child: child,
    );
  }
}

enum _Choice { open, beside, move }
