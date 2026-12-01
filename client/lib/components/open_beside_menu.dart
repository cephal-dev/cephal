import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A right click on [child] offers "Open" and "Open beside" (FR-4.12), on
/// windows wide enough for two notes. [onOpenBeside] null: no menu.
class OpenBesideMenu extends StatelessWidget {
  const OpenBesideMenu({
    super.key,
    required this.onOpen,
    required this.onOpenBeside,
    required this.child,
  });

  final VoidCallback onOpen;
  final VoidCallback? onOpenBeside;
  final Widget child;

  Future<void> _show(BuildContext context, Offset global) async {
    final l10n = AppLocalizations.of(context);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(global);
    final picked = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromLTRB(
        local.dx,
        local.dy,
        overlay.size.width - local.dx,
        overlay.size.height - local.dy,
      ),
      items: [
        PopupMenuItem(value: false, child: Text(l10n.linkPreviewOpen)),
        PopupMenuItem(
          key: const ValueKey('menu-open-beside'),
          value: true,
          child: Text(l10n.openBeside),
        ),
      ],
    );
    if (picked == null) return;
    picked ? onOpenBeside?.call() : onOpen();
  }

  @override
  Widget build(BuildContext context) {
    if (onOpenBeside == null || !NotePanes.fits(context)) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => _show(context, d.globalPosition),
      child: child,
    );
  }
}
