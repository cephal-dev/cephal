import 'package:flutter/material.dart';

class BreadcrumbItem extends StatefulWidget {
  final String label;
  final bool isLast;
  final VoidCallback? onTap;

  const BreadcrumbItem({required this.label, required this.isLast, this.onTap});

  @override
  State<BreadcrumbItem> createState() => BreadcrumbItemState();
}

class BreadcrumbItemState extends State<BreadcrumbItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final color =
        widget.isLast ? theme.colorScheme.surfaceContainerHighest : theme.colorScheme.secondary;

    //final color = widget.isLast ? Colors.white : Colors.blueAccent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor:
          widget.onTap != null
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color:
                _hover && widget.onTap != null
                    ? theme.colorScheme.primary.withValues(alpha: 0.08)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: widget.isLast ? FontWeight.w600 : FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}
