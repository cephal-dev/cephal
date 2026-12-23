import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/photo_capture.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What is added to a note in one tap (FR-3.15, FR-9.7): photos of the phone's
/// library, a photo taken now, a dictation. In the middle, right
/// above the keyboard. A computer has no camera: pictures are chosen among
/// its files.
class NoteAddBar extends StatefulWidget {
  const NoteAddBar({
    super.key,
    required this.noteId,
    required this.onPhoto,
    required this.onDictate,
  });

  final String noteId;

  /// Copies the picture at this path into the note, after the one of block
  /// `previous` when it was chosen with it. Returns its block id, null when it
  /// could not be.
  final Future<String?> Function(String path, String? previous) onPhoto;
  final VoidCallback onDictate;

  static const buttonSize = 44.0;

  @override
  State<NoteAddBar> createState() => _NoteAddBarState();
}

class _NoteAddBarState extends State<NoteAddBar> {
  /// The camera or the library opens once, however many taps.
  var _busy = false;

  /// The last photo added, of those chosen together.
  String? _previous;

  Future<void> _insert(String path) async {
    final id = await widget.onPhoto(path, _previous);
    if (id == null) throw StateError('not added');
    _previous = id;
  }

  Future<void> _photo({required bool camera}) async {
    if (_busy) return;
    _busy = true;
    _previous = null;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    String? problem;
    try {
      if (PhotoCapture.available) {
        final photos = await PhotoCapture.forNote(
          widget.noteId,
          camera: camera,
          insert: _insert,
        );
        if (photos.failed > 0) {
          problem =
              photos.added == 0
                  ? l10n.photoFailed
                  : l10n.photosPartly(photos.added, photos.failed);
        }
      } else {
        for (final path in await MediaPickerService().pickImages()) {
          await _insert(path);
        }
      }
    } on PlatformException catch (e) {
      debugPrint('The camera or the photo library did not open: $e');
      problem =
          e.code.startsWith('camera_access')
              ? l10n.photoRefused
              : l10n.photoFailed;
    } catch (e) {
      debugPrint('Adding a photo to the note failed: $e');
      problem = l10n.photoFailed;
    } finally {
      _busy = false;
    }
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget button(
      String key,
      IconData icon,
      String tooltip,
      VoidCallback onPressed,
    ) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: IconButton.filledTonal(
        key: ValueKey(key),
        icon: Icon(icon),
        iconSize: 22,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(NoteAddBar.buttonSize),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: onPressed,
      ),
    );
    // A tap here is not one outside of the text: the keyboard stays.
    return TextFieldTapRegion(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              button(
                'editor-choose-photo',
                Icons.photo_library_outlined,
                l10n.addButtonChoosePhoto,
                () => _photo(camera: false),
              ),
              if (PhotoCapture.available)
                button(
                  'editor-take-photo',
                  Icons.photo_camera_outlined,
                  l10n.addButtonPhoto,
                  () => _photo(camera: true),
                ),
              button(
                'editor-voice',
                Icons.mic_none,
                l10n.dictate,
                widget.onDictate,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
