import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/home_state_manager.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class BreadcrumbItem extends StatefulWidget {
  final String label;
  final bool isLast;
  final VoidCallback? onTap;
  final Future<void> Function(BlockNode)? onDrop;

  const BreadcrumbItem({
    required this.label,
    required this.isLast,
    this.onTap,
    this.onDrop,
  });

  @override
  State<BreadcrumbItem> createState() => BreadcrumbItemState();
}

class BreadcrumbItemState extends State<BreadcrumbItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textColor =
        widget.isLast
            ? theme.colorScheme.surfaceContainerHighest
            : theme.colorScheme.secondary;

    // Last item: no interactions, plain text
    if (widget.isLast) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      );
    }

    // Non-last without drop: simple tappable chip
    if (widget.onDrop == null) {
      return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color:
                  _hover
                      ? theme.colorScheme.primary.withValues(alpha: 0.08)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ),
      );
    }

    // Drop-enabled item: single container managed by DragTarget builder
    final isDragging = context.watch<HomeStateManager>().isDragging;

    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) => widget.onDrop!(details.data),
      builder: (ctx, candidateData, _) {
        final isDragHovered = candidateData.isNotEmpty;

        final Color bgColor;
        final Border? border;
        final Color resolvedTextColor;

        if (isDragHovered) {
          bgColor = theme.colorScheme.secondary.withValues(alpha: 0.22);
          border = Border.all(color: theme.colorScheme.primary, width: 2);
          resolvedTextColor = theme.colorScheme.secondary;
        } else if (isDragging) {
          bgColor = theme.colorScheme.primaryContainer.withValues(alpha: 0.45);
          border = null;
          resolvedTextColor = theme.colorScheme.secondary.withValues(
            alpha: 0.8,
          );
        } else if (_hover) {
          bgColor = theme.colorScheme.secondary.withValues(alpha: 0.08);
          border = null;
          resolvedTextColor = textColor;
        } else {
          bgColor = Colors.transparent;
          border = null;
          resolvedTextColor = textColor;
        }

        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(6),
                border: border,
              ),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: resolvedTextColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
