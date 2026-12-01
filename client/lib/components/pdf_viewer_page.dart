import 'package:Cephal/l10n/app_localizations.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:url_launcher/url_launcher.dart';

class PdfViewerPage extends StatefulWidget {
  final String filePath;
  final String title;

  const PdfViewerPage({super.key, required this.filePath, required this.title});

  /// Opens the PDF in-app on mobile, falls back to the system viewer on Linux.
  static Future<void> open(
    BuildContext context,
    String filePath,
    String title,
  ) async {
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
        builder: (_) => PdfViewerPage(filePath: filePath, title: title),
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
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.zoom_in),
            tooltip: AppLocalizations.of(context).zoomIn,
            onPressed:
                () =>
                    _controller.zoomLevel = (_controller.zoomLevel + 0.25)
                        .clamp(0.5, 5.0),
          ),
          IconButton(
            icon: const Icon(Icons.zoom_out),
            tooltip: AppLocalizations.of(context).zoomOut,
            onPressed:
                () =>
                    _controller.zoomLevel = (_controller.zoomLevel - 0.25)
                        .clamp(0.5, 5.0),
          ),
        ],
      ),
      body: SfPdfViewer.file(
        File(widget.filePath),
        controller: _controller,
        canShowScrollHead: true,
        canShowScrollStatus: true,
        enableDoubleTapZooming: true,
      ),
    );
  }
}
