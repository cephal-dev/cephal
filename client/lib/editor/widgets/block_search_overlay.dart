import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/database/block_reference_database.dart';

import 'package:material_ui/material_ui.dart';

/// Autocomplete overlay shown when the user types `((` in a block (FR-5.10).
/// Lists the blocks matching the text typed after it; selecting one inserts
/// `((block-id))`.
class BlockSearchOverlay extends StatefulWidget {
  final String query;

  /// The block being typed in: a block cannot reference itself.
  final String? excludeBlockId;
  final void Function(String blockId) onSelect;

  const BlockSearchOverlay({
    super.key,
    required this.query,
    required this.onSelect,
    this.excludeBlockId,
  });

  @override
  State<BlockSearchOverlay> createState() => _BlockSearchOverlayState();
}

class _BlockSearchOverlayState extends State<BlockSearchOverlay> {
  List<SearchResult> _results = [];
  String _searched = '';

  @override
  void initState() {
    super.initState();
    _search(widget.query);
  }

  @override
  void didUpdateWidget(BlockSearchOverlay old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _search(widget.query);
  }

  Future<void> _search(String query) async {
    final results = await BlockReferenceDatabase.instance.searchReferenceable(
      query,
      excludeBlockId: widget.excludeBlockId,
    );
    // Typing went on while the search ran: a newer result will follow.
    if (!mounted || query != widget.query) return;
    setState(() {
      _results = results;
      _searched = query;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String hint;
    if (widget.query.trim().isEmpty) {
      hint = AppLocalizations.of(context).typeToSearchBlocks;
    } else if (_searched == widget.query && _results.isEmpty) {
      hint = AppLocalizations.of(context).noBlocksFound;
    } else {
      hint = '';
    }

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 280),
          child:
              hint.isNotEmpty || _results.isEmpty
                  ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      hint,
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  )
                  : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _results.length,
                    itemBuilder: (context, index) {
                      final r = _results[index];
                      return ListTile(
                        leading: const Icon(Icons.notes, size: 18),
                        title: Text(
                          r.content,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          r.noteTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                        dense: true,
                        onTap: () => widget.onSelect(r.blockId),
                      );
                    },
                  ),
        ),
      ),
    );
  }
}
