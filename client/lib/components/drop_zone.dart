import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:material_ui/material_ui.dart';

class DropZone extends StatelessWidget {
  final List<BlockNode> nodes;
  final Future<void> Function(BlockNode) onDroppedToRoot;

  const DropZone({
    super.key,
    required this.nodes,
    required this.onDroppedToRoot,
  });

  @override
  Widget build(BuildContext context) {
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        return !nodes.any((n) => n.id == details.data.id);
      },
      onAcceptWithDetails: (details) => onDroppedToRoot(details.data),
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: isHovered ? 48 : 6,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color:
                isHovered
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child:
              isHovered
                  ? Text(
                    AppLocalizations.of(context).moveToRoot,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                  : null,
        );
      },
    );
  }
}
