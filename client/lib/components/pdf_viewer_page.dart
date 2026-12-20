import 'package:Cephal/components/file_rename.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

class PdfViewerPage extends StatefulWidget {
  final String filePath;
  final String title;

  /// The PDF's block and its reference: given, its name in the bar renames
  /// it (#251).
  final String? blockId;
  final String? reference;

  const PdfViewerPage({
    super.key,
    required this.filePath,
    required this.title,
    this.blockId,
    this.reference,
  });

  /// Opens the PDF in-app on mobile, falls back to the system viewer on
  /// desktop. With [blockId] and [reference], its name can be changed.
  static Future<void> open(
    BuildContext context,
    String filePath,
    String title, {
    String? blockId,
    String? reference,
  }) async {
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      final uri = Uri.file(filePath);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
      return;
    }

    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PdfViewerPage(
              filePath: filePath,
              title: title,
              blockId: blockId,
              reference: reference,
            ),
      ),
    );
  }

  @override
  State<PdfViewerPage> createState() => _PdfViewerPageState();
}

class _PdfViewerPageState extends State<PdfViewerPage> {
  final _controller = PdfViewerController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title:
            widget.blockId != null && widget.reference != null
                ? EditableFileTitle(
                  blockId: widget.blockId!,
                  reference: widget.reference!,
                )
                : Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.zoom_in),
            tooltip: AppLocalizations.of(context).zoomIn,
            onPressed: () {
              if (_controller.isReady) _controller.zoomUp();
            },
          ),
          IconButton(
            icon: const Icon(Icons.zoom_out),
            tooltip: AppLocalizations.of(context).zoomOut,
            onPressed: () {
              if (_controller.isReady) _controller.zoomDown();
            },
          ),
        ],
      ),
      body: PdfViewer.file(
        widget.filePath,
        controller: _controller,
        params: PdfViewerParams(
          // A thumb to drag through the pages, showing the page number.
          viewerOverlayBuilder:
              (context, size, handleLinkTap) => [
                PdfViewerScrollThumb(
                  controller: _controller,
                  thumbBuilder:
                      (context, thumbSize, pageNumber, controller) =>
                          _PageThumb(pageNumber: pageNumber),
                ),
              ],
        ),
      ),
    );
  }
}

/// The scroll thumb of the viewer: the number of the page shown.
class _PageThumb extends StatelessWidget {
  const _PageThumb({required this.pageNumber});

  final int? pageNumber;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(color: scheme.shadow.withValues(alpha: 0.2), blurRadius: 4),
        ],
      ),
      child: Center(
        child: Text(
          pageNumber?.toString() ?? '',
          style: TextStyle(color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
