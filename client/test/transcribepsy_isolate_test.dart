import 'dart:async';
import 'dart:io';

import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcribepsy_transcriber.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  // #227: the progress callback holds the voice sheet's state, which holds
  // a Timer; nothing of it may travel to the worker isolate.
  test(
    'a progress callback holding a Timer does not go to the isolate',
    () async {
      final dir = await Directory.systemTemp.createTemp('transcribepsy');
      addTearDown(() => dir.delete(recursive: true));
      final timer = Timer(const Duration(hours: 1), () {});
      addTearDown(timer.cancel);
      final transcriber = TranscribePsyTranscriber(SpeechModel.store(dir.path));

      // The WAV does not exist: the job fails inside the isolate, which shows
      // it got there; an unsendable closure fails before, with ArgumentError.
      await expectLater(
        transcriber.transcribe(
          p.join(dir.path, 'missing.wav'),
          onProgress: (_) => timer.isActive,
        ),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
}
