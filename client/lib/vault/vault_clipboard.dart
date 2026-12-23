import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Copies what is in the vault. A secret leaves the clipboard after
/// [clearAfter], and is marked as one where the system allows it: not shown
/// in Android's preview of the clipboard, nor sent to the user's other Apple
/// devices.
class VaultClipboard {
  VaultClipboard._();

  static const clearAfter = Duration(seconds: 30);
  static const _channel = MethodChannel('cephal/clipboard');
  static Timer? _clear;

  static Future<void> copy(String text, {bool secret = false}) async {
    _clear?.cancel();
    _clear = null;
    if (!secret) return Clipboard.setData(ClipboardData(text: text));
    var native = false;
    if (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
      try {
        await _channel.invokeMethod('copySecret', {
          'text': text,
          'seconds': clearAfter.inSeconds,
        });
        native = true;
      } catch (e) {
        debugPrint('Copying a secret natively failed: ${e.runtimeType}');
      }
    }
    if (!native) await Clipboard.setData(ClipboardData(text: text));
    // iOS erases it itself, also once the app is left.
    if (native && Platform.isIOS) return;
    _clear = Timer(clearAfter, () => unawaited(_erase(text)));
  }

  /// Erases [text] if it is still what the clipboard holds.
  static Future<void> _erase(String text) async {
    try {
      final now = await Clipboard.getData(Clipboard.kTextPlain);
      if (now?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (e) {
      debugPrint('Clearing the clipboard failed: ${e.runtimeType}');
    }
  }
}
