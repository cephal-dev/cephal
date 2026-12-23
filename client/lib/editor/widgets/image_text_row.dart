import 'dart:async';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:material_ui/material_ui.dart';

/// Under an image of a note in which text was read (FR-9.3): "Add the image
/// text", in the place where "Image text" stands once it is there (derived
/// text design §3). Nothing under an image without text, or not read yet.
class ImageTextRow extends StatefulWidget {
  const ImageTextRow({
    super.key,
    required this.blockId,
    required this.onAdd,
    required this.style,
  });

  final String blockId;

  /// Puts the text under the image; the row waits for it.
  final Future<void> Function() onAdd;
  final ButtonStyle style;

  /// A word or a number, not a stray sign read in a photo.
  static bool isText(String? read) =>
      read != null &&
      RegExp(r'\p{L}{2}|\p{N}{2}', unicode: true).hasMatch(read);

  @override
  State<ImageTextRow> createState() => _ImageTextRowState();
}

class _ImageTextRowState extends State<ImageTextRow> {
  bool _hasText = false;
  bool _adding = false;
  late final List<StreamSubscription<void>> _changes;

  @override
  void initState() {
    super.initState();
    _look();
    _changes = [
      // Read here just now, or on another device.
      MediaIndexer.textRead
          .where((id) => id == widget.blockId)
          .listen((_) => _look()),
      SyncEvents.stream.listen((_) => _look()),
    ];
  }

  @override
  void dispose() {
    for (final change in _changes) {
      change.cancel();
    }
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final text = await BlockPropertyDatabase.getValue(
        await BlockDatabase.instance.database,
        widget.blockId,
        BlockPropertyDatabase.keyExtractedText,
      );
      final has = ImageTextRow.isText(text);
      if (mounted && has != _hasText) setState(() => _hasText = has);
    } catch (e) {
      debugPrint('Looking for the text of an image failed: $e');
    }
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      await widget.onAdd();
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasText) return const SizedBox.shrink();
    return TextButton.icon(
      key: ValueKey('image-text-${widget.blockId}'),
      onPressed: _adding ? null : _add,
      icon:
          _adding
              ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
              : const Icon(Icons.notes, size: 18),
      label: Text(AppLocalizations.of(context).imageTextAdd),
      style: widget.style,
    );
  }
}
