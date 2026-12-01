import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_handler/share_handler.dart';

/// Service for handling shared media from other apps.
class ShareHandlerService {
  final ValueNotifier<SharedMedia?> sharedMediaNotifier = ValueNotifier(null);
  StreamSubscription? _subscription;

  /// Initializes the share handler.
  Future<void> init() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return;
    }

    final handler = ShareHandlerPlatform.instance;

    // Handle media shared while app was closed
    final initialMedia = await handler.getInitialSharedMedia();
    if (initialMedia != null) {
      sharedMediaNotifier.value = initialMedia;
    }

    _subscription = handler.sharedMediaStream.listen((SharedMedia media) {
      sharedMediaNotifier.value = media;
    });
  }

  Future<void> initAndListen(void Function(SharedMedia media) onMedia) async {
    await init();

    sharedMediaNotifier.addListener(() {
      final media = sharedMediaNotifier.value;
      if (media != null) {
        onMedia(media);
      }
    });

    // Content shared while the app was closed was stored by [init] before the
    // listener existed: deliver it now, otherwise it would be lost.
    final pending = sharedMediaNotifier.value;
    if (pending != null) onMedia(pending);
  }

  /// Cleans up resources.
  void dispose() {
    _subscription?.cancel();
    sharedMediaNotifier.dispose();
  }
}
