import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/home_state_manager.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// One folder of the breadcrumb. The last one is the folder being shown:
/// plain, bolder text. The others open their folder on a tap and, with
/// [onDrop], take the notes and folders dragged onto them.
class BreadcrumbItem extends StatefulWidget {
  final String label;
  final bool isLast;
  final VoidCallback? onTap;
  final Future<void> Function(BlockNode)? onDrop;

  /// Shown before the label (the root has a home icon).
  final IconData? icon;

  const BreadcrumbItem({
    super.key,
    required this.label,
    required this.isLast,
    this.onTap,
    this.onDrop,
    this.icon,
  });

  @override
  State<BreadcrumbItem> createState() => BreadcrumbItemState();
}

class BreadcrumbItemState extends State<BreadcrumbItem> {
  bool _hover = false;

  Widget _content(ThemeData theme, Color color) {
    final style =
        widget.isLast
            ? theme.textTheme.titleMedium?.copyWith(color: color, fontSize: 17)
            : theme.textTheme.bodyLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w500,
              fontSize: 15,
            );
    final text = Text(
      widget.label,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (widget.icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(widget.icon, size: 19, color: color),
        const SizedBox(width: 6),
        Flexible(child: text),
      ],
    );
  }

  Widget _box({
    required ThemeData theme,
    required Color background,
    required Color foreground,
    Border? border,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
        border: border ?? Border.all(color: Colors.transparent, width: 1.5),
      ),
      child: _content(theme, foreground),
    );
  }

  Widget _interactive(Widget child) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    cursor: SystemMouseCursors.click,
    child: GestureDetector(onTap: widget.onTap, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // The folder being shown: no interactions.
    if (widget.isLast) {
      return _box(
        theme: theme,
        background: Colors.transparent,
        foreground: scheme.onSurface,
      );
    }

    final idle = _hover ? scheme.surfaceContainerHigh : Colors.transparent;
    final idleText = _hover ? scheme.onSurface : scheme.onSurfaceVariant;

    if (widget.onDrop == null) {
      return _interactive(
        _box(theme: theme, background: idle, foreground: idleText),
      );
    }

    final isDragging = context.watch<HomeStateManager>().isDragging;
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) => widget.onDrop!(details.data),
      builder: (ctx, candidateData, _) {
        final isDragHovered = candidateData.isNotEmpty;
        if (isDragHovered) {
          return _interactive(
            _box(
              theme: theme,
              background: scheme.primaryContainer,
              foreground: scheme.onPrimaryContainer,
              border: Border.all(color: scheme.primary, width: 1.5),
            ),
          );
        }
        if (isDragging) {
          return _interactive(
            _box(
              theme: theme,
              background: scheme.primaryContainer.withValues(alpha: 0.4),
              foreground: scheme.onSurface,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.35),
                width: 1.5,
              ),
            ),
          );
        }
        return _interactive(
          _box(theme: theme, background: idle, foreground: idleText),
        );
      },
    );
  }
}
