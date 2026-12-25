import 'dart:async';

import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/note_sections.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// What a preview shows (FR-5.16): a note found by its title (a `[[link]]`,
/// with its heading for FR-5.15) or by its id (a backlink, with the block
/// that links).
@immutable
class LinkPreviewTarget {
  const LinkPreviewTarget.link(String link)
    : _link = link,
      noteId = null,
      blockId = null;

  const LinkPreviewTarget.note(String this.noteId, {this.blockId})
    : _link = null;

  final String? _link;
  final String? noteId;
  final String? blockId;

  String? get title =>
      _link == null ? null : BlockParser.splitLink(_link).title;
  String? get heading =>
      _link == null ? null : BlockParser.splitLink(_link).heading;

  @override
  bool operator ==(Object other) =>
      other is LinkPreviewTarget &&
      other._link == _link &&
      other.noteId == noteId &&
      other.blockId == blockId;

  @override
  int get hashCode => Object.hash(_link, noteId, blockId);
}

/// Whether previews follow the pointer: on desktop. Phones open them from
/// the menu of a long press.
bool get previewOnHover => switch (defaultTargetPlatform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  _ => false,
};

/// The card of a preview: the start of the note, or the section under the
/// heading, read-only and scrollable, with an "Open" action (FR-5.16).
class LinkPreviewCard extends StatefulWidget {
  const LinkPreviewCard({
    super.key,
    required this.target,
    required this.onOpen,
    this.onOpenBeside,
    this.maxHeight = 320,
  });

  final LinkPreviewTarget target;
  final VoidCallback onOpen;

  /// "Open beside" (FR-4.12), on wide windows only.
  final VoidCallback? onOpenBeside;
  final double maxHeight;

  static const width = 360.0;

  @override
  State<LinkPreviewCard> createState() => _LinkPreviewCardState();
}

class _LinkPreviewCardState extends State<LinkPreviewCard> {
  bool _loaded = false;
  bool _found = false;
  String _title = '';
  bool _headingMissing = false;
  List<SectionBlock> _blocks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final target = widget.target;
    final noteId =
        target.noteId ??
        await LinkDatabase.instance.getNoteIdByTitle(target.title ?? '');
    if (noteId == null) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    final db = await BlockDatabase.instance.database;
    final blocks = await NoteSections.blocksOf(db, noteId);
    String? headingId;
    var missing = false;
    final heading = target.heading;
    if (heading != null) {
      headingId =
          NoteOutline.find(NoteSections.headingsIn(blocks), heading)?.blockId;
      missing = headingId == null;
    } else if (target.blockId != null) {
      // A backlink: the section that holds the block.
      final at = blocks.indexWhere((b) => b.id == target.blockId);
      for (var i = at; i > 0; i--) {
        if (NoteOutline.levelOf(blocks[i].type) != null) {
          headingId = blocks[i].id;
          break;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _found = true;
      _title = blocks.isEmpty ? '' : InlineStyles.plain(blocks.first.text);
      _headingMissing = missing;
      _blocks = NoteSections.sectionIn(blocks, headingId: headingId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget body;
    if (!_loaded) {
      body = const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (!_found) {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          l10n.linkPreviewNotFound,
          style: theme.textTheme.bodyMedium,
        ),
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _title.trim().isEmpty ? l10n.untitled : _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (widget.onOpenBeside case final beside?)
                  TextButton(
                    key: const ValueKey('preview-open-beside'),
                    onPressed: beside,
                    child: Text(l10n.openBeside),
                  ),
                TextButton(
                  key: const ValueKey('preview-open'),
                  onPressed: widget.onOpen,
                  child: Text(l10n.linkPreviewOpen),
                ),
              ],
            ),
          ),
          if (_headingMissing)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                l10n.linkPreviewHeadingMissing(widget.target.heading ?? ''),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          const Divider(height: 1),
          Flexible(
            child:
                _blocks.every((b) => b.text.trim().isEmpty)
                    ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        l10n.linkPreviewEmpty,
                        style: theme.textTheme.bodySmall,
                      ),
                    )
                    : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      children: [
                        for (final b in _blocks) PreviewBlock(block: b),
                      ],
                    ),
          ),
        ],
      );
    }
    return Material(
      key: const ValueKey('link-preview'),
      elevation: 8,
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LinkPreviewCard.width,
          maxHeight: widget.maxHeight,
        ),
        child: body,
      ),
    );
  }
}

/// One block of a note drawn plainly by type: in the link preview, and in a
/// note opened read-only because it holds a block of a newer version.
class PreviewBlock extends StatelessWidget {
  const PreviewBlock({super.key, required this.block});

  final SectionBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = InlineStyles.plain(block.text);
    final body = theme.textTheme.bodyMedium;
    Widget line(String prefix, String text, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text('$prefix$text', style: style),
    );
    // A drawn box: not every font has ☐ and ☑.
    Widget checkLine(IconData icon, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 8),
            child: Icon(icon, size: 18, color: scheme.outline),
          ),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
    return switch (block.type) {
      BlockType.heading1 => line('', text, theme.textTheme.titleMedium),
      BlockType.heading2 => line('', text, theme.textTheme.titleSmall),
      BlockType.heading3 => line(
        '',
        text,
        body?.copyWith(fontWeight: FontWeight.w600),
      ),
      BlockType.listItem || BlockType.numberedItem => line('•  ', text, body),
      BlockType.todoItem => checkLine(Icons.check_box_outline_blank, body),
      BlockType.todoDone => checkLine(
        Icons.check_box,
        body?.copyWith(
          decoration: TextDecoration.lineThrough,
          color: scheme.outline,
        ),
      ),
      BlockType.quote => Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: scheme.outline, width: 3)),
        ),
        child: Text(text, style: body?.copyWith(fontStyle: FontStyle.italic)),
      ),
      BlockType.code || BlockType.query => Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(block.text, style: body?.copyWith(fontFamily: 'monospace')),
      ),
      BlockType.image => line('🖼  ', '', body),
      BlockType.document => line('📄  ', '', body),
      BlockType.file => line('📎  ', block.text.split('/').last, body),
      BlockType.audio => line('🎙  ', block.text.split('/').last, body),
      BlockType.webbookmark => line('🔗  ', block.text, body),
      BlockType.vaultRef => line(
        '🔒  ',
        AppLocalizations.of(context).secretCard,
        body,
      ),
      // Sync design §7.7: its text may not mean what it seems.
      BlockType.unknown => NewerBlockCard(key: ValueKey('newer-${block.id}')),
      _ => line('', text, body),
    };
  }
}

/// A preview card that floats near the pointer and stays open while the
/// pointer is on the link or on the card (FR-5.16).
class LinkPreviewPopup {
  LinkPreviewPopup({required this.context});

  final BuildContext context;

  /// How long the pointer rests on a link before its preview shows.
  static const delay = Duration(milliseconds: 500);

  OverlayEntry? _entry;
  LinkPreviewTarget? _shown;
  LinkPreviewTarget? _pending;
  Timer? _showTimer;
  Timer? _hideTimer;
  bool _overCard = false;

  LinkPreviewTarget? get shown => _shown;

  /// The pointer rests at [global] over [target]: show its preview after
  /// [delay], or at once while Ctrl / Cmd is held.
  void hover(
    LinkPreviewTarget target,
    Offset global, {
    required VoidCallback Function(LinkPreviewTarget) onOpen,
    VoidCallback Function(LinkPreviewTarget)? onOpenBeside,
  }) {
    _hideTimer?.cancel();
    if (target == _shown && _entry != null) return;
    if (target == _pending && (_showTimer?.isActive ?? false)) return;
    _pending = target;
    _showTimer?.cancel();
    final keyboard = HardwareKeyboard.instance;
    final now = keyboard.isControlPressed || keyboard.isMetaPressed;
    _showTimer = Timer(now ? Duration.zero : delay, () {
      _pending = null;
      _show(target, global, onOpen(target), onOpenBeside?.call(target));
    });
  }

  /// The pointer left the link: the card goes, unless the pointer moves onto
  /// it.
  void leave() {
    _showTimer?.cancel();
    _pending = null;
    if (_entry == null) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 300), () {
      if (!_overCard) hide();
    });
  }

  void hide() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _entry?.remove();
    _entry = null;
    _shown = null;
    _overCard = false;
  }

  void dispose() => hide();

  void _show(
    LinkPreviewTarget target,
    Offset global,
    VoidCallback onOpen, [
    VoidCallback? onOpenBeside,
  ]) {
    if (!context.mounted) return;
    hide();
    final overlay = Overlay.of(context);
    final box = overlay.context.findRenderObject() as RenderBox?;
    final size = box?.size ?? MediaQuery.sizeOf(context);
    final local = box?.globalToLocal(global) ?? global;
    const height = 320.0;
    final left = (local.dx - 24).clamp(
      8.0,
      (size.width - LinkPreviewCard.width - 8).clamp(8.0, double.infinity),
    );
    // Below the pointer, or above it when there is no room.
    final below = local.dy + 18;
    final top =
        below + height <= size.height - 8
            ? below
            : (local.dy - 12 - height).clamp(8.0, double.infinity);
    _shown = target;
    _entry = OverlayEntry(
      builder:
          (_) => Positioned(
            left: left,
            top: top,
            child: MouseRegion(
              onEnter: (_) {
                _overCard = true;
                _hideTimer?.cancel();
              },
              onExit: (_) {
                _overCard = false;
                leave();
              },
              child: TextFieldTapRegion(
                child: LinkPreviewCard(
                  target: target,
                  maxHeight: height,
                  onOpen: () {
                    hide();
                    onOpen();
                  },
                  onOpenBeside:
                      onOpenBeside == null
                          ? null
                          : () {
                            hide();
                            onOpenBeside();
                          },
                ),
              ),
            ),
          ),
    );
    overlay.insert(_entry!);
  }
}

/// Shows the preview of [target] in a sheet: the long press menu of a link
/// on a phone (FR-5.16).
Future<void> showLinkPreviewSheet(
  BuildContext context,
  LinkPreviewTarget target, {
  required VoidCallback onOpen,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder:
      (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: LinkPreviewCard(
            target: target,
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.6,
            onOpen: () {
              Navigator.pop(sheet);
              onOpen();
            },
          ),
        ),
      ),
);

/// Shows the preview of a backlink's note when the pointer rests on [child]
/// (FR-5.16). Does nothing on phones.
class LinkPreviewHover extends StatefulWidget {
  const LinkPreviewHover({
    super.key,
    required this.target,
    required this.onOpen,
    required this.child,
  });

  final LinkPreviewTarget target;
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<LinkPreviewHover> createState() => _LinkPreviewHoverState();
}

class _LinkPreviewHoverState extends State<LinkPreviewHover> {
  LinkPreviewPopup? _popup;

  @override
  void dispose() {
    _popup?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!previewOnHover) return widget.child;
    return MouseRegion(
      onHover:
          (event) => (_popup ??= LinkPreviewPopup(context: context)).hover(
            widget.target,
            event.position,
            onOpen: (_) => widget.onOpen,
          ),
      onExit: (_) => _popup?.leave(),
      child: widget.child,
    );
  }
}

/// A block made by a newer version of Cephal (sync design §7.7): not shown,
/// kept as it is.
class NewerBlockCard extends StatelessWidget {
  const NewerBlockCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.upgrade, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppLocalizations.of(context).newerBlock,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
