import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/web/page_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// "Create a note" (FR-4.3): while a PDF or a link of the home screen is
/// dragged, a zone at the bottom of the list. Dropped there, the item goes
/// into a new note named after the page or the PDF, which opens.
class CreateNoteDropZone extends StatelessWidget {
  const CreateNoteDropZone({super.key, required this.onCreated});

  /// Opens the new note. The zone leaves the screen as the drag ends, so it
  /// cannot open it from its own context.
  final void Function(String noteId) onCreated;

  static const zoneKey = ValueKey('create-note-drop-zone');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails:
          (details) => RefactoringService.canBecomeNote(details.data.type),
      onAcceptWithDetails:
          (details) => create(context, details.data, onCreated: onCreated),
      builder: (context, candidates, _) {
        final over = candidates.isNotEmpty;
        return AnimatedContainer(
          key: zoneKey,
          duration: const Duration(milliseconds: 150),
          height: 72,
          decoration: BoxDecoration(
            color:
                over
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHigh.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: over ? scheme.primary : scheme.outlineVariant,
              width: over ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.12),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.note_add_outlined,
                color: over ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                l10n.createNoteDrop,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: over ? scheme.onPrimaryContainer : scheme.onSurface,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Makes the note around [item] and opens it; the message offers an Undo.
  static Future<void> create(
    BuildContext context,
    BlockNode item, {
    required void Function(String noteId) onCreated,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final manager = context.read<HomeStateManager>();
    manager.setDragging(false);
    await OpenEditors.saveAll();
    final isLink = item.type == BlockType.webbookmark;
    if (isLink) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.webCaptureReading),
          duration: const Duration(minutes: 1),
        ),
      );
    }
    final RefactoringResult result;
    try {
      final content = await contentFor(item);
      result = await RefactoringService.instance.noteFromItem(
        item.id,
        content.title,
        pageText: content.pageText,
      );
    } catch (e) {
      debugPrint('Could not make a note of ${item.id}: $e');
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(l10n.refactorFailed)));
      return;
    }
    await manager.refreshCurrentView();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.createNoteDone),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: l10n.refactorUndo,
          onPressed: () async {
            await result.undo();
            await manager.refreshCurrentView();
          },
        ),
      ),
    );
    onCreated(result.newNoteId!);
  }

  /// The note's title: the page's title for a link (its site's name when
  /// the page cannot be read), the first line of its text for a PDF (its
  /// file name when it has none).
  static Future<String> titleFor(BlockNode item, {PageFetcher? fetcher}) async =>
      (await contentFor(item, fetcher: fetcher)).title;

  /// The note's title, and for a link the page's text, which goes under the
  /// link, folded (derived text design §1); null when it cannot be read.
  static Future<({String title, String? pageText})> contentFor(
    BlockNode item, {
    PageFetcher? fetcher,
  }) async {
    final content = item.blockContent.content ?? '';
    if (item.type == BlockType.webbookmark) {
      try {
        final page = await PageText(
          fetcher: fetcher ?? PageFetcher(timeout: const Duration(seconds: 8)),
        ).read(content);
        final title = page.title.trim();
        final text = PageText.markdownOf(page);
        return (
          title: title.isEmpty ? BookmarkCard.hostOf(content) : title,
          pageText: text.trim().isEmpty ? null : text,
        );
      } catch (e) {
        debugPrint('No page for $content: $e');
      }
      return (title: BookmarkCard.hostOf(content), pageText: null);
    }
    final db = await BlockDatabase.instance.database;
    final text = await BlockPropertyDatabase.getValue(
      db,
      item.id,
      BlockPropertyDatabase.keyExtractedText,
    );
    final line = pdfTitleFrom(text);
    if (line != null) return (title: line, pageText: null);
    final name = content.split('/').last;
    final dot = name.lastIndexOf('.');
    return (
      title: dot > 0 ? name.substring(0, dot) : name,
      pageText: null,
    );
  }

  /// The first line of a PDF's [text] that reads as a title: some letters,
  /// not a whole paragraph.
  static String? pdfTitleFrom(String? text) {
    if (text == null) return null;
    for (final raw in text.split('\n').take(12)) {
      final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.length < 3) continue;
      if (!RegExp(r'\p{L}{2}', unicode: true).hasMatch(line)) continue;
      if (line.length > 120) return null;
      return line;
    }
    return null;
  }
}
