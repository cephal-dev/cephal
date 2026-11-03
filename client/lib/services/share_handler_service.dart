import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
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
  }

  /// Handles shared media by processing text and file attachments.
  void handleSharedMedia(SharedMedia media) {
    // Shared text
    if (media.content != null) {
      debugPrint('Shared text: ${media.content}');
      // TODO: Process shared text
    }

    // Shared files (images, videos, etc.)
    if (media.attachments != null) {
      for (final attachment in media.attachments!) {
        debugPrint('Shared file: ${attachment?.path}');
        // TODO: Process shared files
      }
    }
  }

  /// Cleans up resources.
  void dispose() {
    _subscription?.cancel();
    sharedMediaNotifier.dispose();
  }
}
