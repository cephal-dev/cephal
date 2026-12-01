import 'package:material_ui/material_ui.dart';

/// Where files dropped from the desktop land (FR-11.3).
///
/// The operating system tells the window where the drop happened, not which
/// widget is under it, and every drop target under the pointer would be told.
/// So the home screen has a single drop target, and the widgets that mean
/// "this folder" (a folder tile, a breadcrumb item) register here as
/// [ImportDropRegion]s. The smallest region under the pointer wins.
class ImportDropRegistry {
  ImportDropRegistry._();

  static final ImportDropRegistry instance = ImportDropRegistry._();

  final Set<ImportDropRegionState> _regions = {};

  /// The region the pointer is over while files are dragged, to light it up.
  final ValueNotifier<ImportDropRegionState?> hovered = ValueNotifier(null);

  /// The folder under [global], if a region is there: `found` is false when
  /// none is (the caller then uses the folder being shown), and `folderId` is
  /// null for the root.
  ({bool found, String? folderId}) resolve(Offset global) {
    final region = _regionAt(global);
    return (found: region != null, folderId: region?.widget.folderId);
  }

  /// Lights up the region under [global], or none when it is null.
  void hover(Offset? global) {
    hovered.value = global == null ? null : _regionAt(global);
  }

  ImportDropRegionState? _regionAt(Offset global) {
    ImportDropRegionState? best;
    var bestArea = double.infinity;
    for (final region in _regions) {
      final rect = region.globalRect;
      if (rect == null || !rect.contains(global)) continue;
      final area = rect.width * rect.height;
      if (area < bestArea) {
        best = region;
        bestArea = area;
      }
    }
    return best;
  }

  @visibleForTesting
  int get regionCount => _regions.length;
}

/// Marks [child] as a place a Markdown file can be dropped on: the file
/// becomes a note in [folderId] (null = the root).
class ImportDropRegion extends StatefulWidget {
  const ImportDropRegion({
    super.key,
    required this.folderId,
    required this.child,
  });

  final String? folderId;
  final Widget child;

  @override
  State<ImportDropRegion> createState() => ImportDropRegionState();
}

class ImportDropRegionState extends State<ImportDropRegion> {
  @override
  void initState() {
    super.initState();
    ImportDropRegistry.instance._regions.add(this);
  }

  @override
  void dispose() {
    final registry = ImportDropRegistry.instance;
    registry._regions.remove(this);
    if (registry.hovered.value == this) registry.hovered.value = null;
    super.dispose();
  }

  /// Where this region is on screen, cut to the list it scrolls in (a tile
  /// half scrolled away must not claim the space of what is above it).
  Rect? get globalRect {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    var rect = box.localToGlobal(Offset.zero) & box.size;

    final scrollBox = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (scrollBox is RenderBox && scrollBox.attached && scrollBox.hasSize) {
      rect = rect.intersect(
        scrollBox.localToGlobal(Offset.zero) & scrollBox.size,
      );
    }
    return rect.isEmpty ? null : rect;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return ValueListenableBuilder<ImportDropRegionState?>(
      valueListenable: ImportDropRegistry.instance.hovered,
      child: widget.child,
      builder: (context, hovered, child) {
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: hovered == this ? color.withValues(alpha: 0.12) : null,
            border: hovered == this ? Border.all(color: color, width: 2) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );
      },
    );
  }
}
