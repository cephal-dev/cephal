import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:Cephal/semantic/bert.dart';
import 'package:Cephal/semantic/byte_pair.dart';
import 'package:Cephal/semantic/modern_bert.dart';
import 'package:Cephal/semantic/piece_tokenizer.dart';
import 'package:Cephal/semantic/safetensors.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/semantic/wordpiece.dart';

/// Turns texts into unit vectors (FR-7.8).
abstract class Embedder {
  /// Length of the vectors.
  int get dimension;

  Future<List<Float32List>> embed(List<String> texts);

  /// How many tokens the model reads for each text, its start and end
  /// tokens included, before any cut: what passages are measured with
  /// (`NoteChunker`).
  Future<List<int>> countTokens(List<String> texts);

  Future<void> close();
}

/// The model run in this isolate: for tests and tools.
class LocalEmbedder implements Embedder {
  LocalEmbedder(this._model, this._tokenizer, {this.maxTokens = 128});

  /// Reads the model in [directory]: granite-embedding R2 (`model.safetensors`
  /// and `tokenizer.json`), the app's, or bge-micro (`model.safetensors` and
  /// `vocab.txt`), still read by tests and benchmarks.
  static Future<LocalEmbedder> load(
    String directory, {
    int maxTokens = 128,
  }) async {
    final weights = SafeTensors.parse(
      await File('$directory/model.safetensors').readAsBytes(),
    );
    // bge-micro's folder may also hold a `tokenizer.json` (a WordPiece one):
    // its `vocab.txt` tells it apart.
    final vocab = File('$directory/vocab.txt');
    if (await vocab.exists()) {
      return LocalEmbedder(
        BertModel.fromSafeTensors(weights),
        WordPiece.fromVocabText(await vocab.readAsString()),
        maxTokens: maxTokens,
      );
    }
    return LocalEmbedder(
      ModernBertModel.fromSafeTensors(weights),
      BytePair.fromJson(await File('$directory/tokenizer.json').readAsString()),
      maxTokens: maxTokens,
    );
  }

  final SentenceModel _model;
  final PieceTokenizer _tokenizer;

  /// Longer texts are cut: the time grows with the length, and the start of
  /// a paragraph says what it is about.
  final int maxTokens;

  @override
  int get dimension => _model.dimension;

  Float32List embedOne(String text) => Vectors.normalize(
    _model.embed(_tokenizer.encode(text, maxLength: maxTokens)),
  );

  @override
  Future<List<Float32List>> embed(List<String> texts) async => [
    for (final t in texts) embedOne(t),
  ];

  int countOne(String text) =>
      _tokenizer.encode(text, maxLength: 1 << 30).length;

  @override
  Future<List<int>> countTokens(List<String> texts) async => [
    for (final t in texts) countOne(t),
  ];

  @override
  Future<void> close() async {}
}

/// The model run in a background isolate (FR-7.14): computing a vector takes
/// tens of milliseconds and must never hold up typing or the screen. The
/// model is read once, when the isolate starts.
class IsolateEmbedder implements Embedder {
  IsolateEmbedder._(
    this._isolate,
    this._requests,
    this._responses,
    this.dimension,
  );

  static Future<IsolateEmbedder> start(
    String directory, {
    int maxTokens = 128,
  }) async {
    final responses = ReceivePort();
    final isolate = await Isolate.spawn(
      _main,
      (responses.sendPort, directory, maxTokens),
      debugName: 'embedder',
      errorsAreFatal: false,
    );
    final stream = responses.asBroadcastStream();
    final first = await stream.first;
    if (first is String) {
      responses.close();
      isolate.kill();
      throw StateError('The embedding model could not be read: $first');
    }
    final (SendPort requests, int dimension) = first as (SendPort, int);
    return IsolateEmbedder._(isolate, requests, stream, dimension);
  }

  final Isolate _isolate;
  final SendPort _requests;
  final Stream<dynamic> _responses;
  @override
  final int dimension;
  var _next = 0;

  @override
  Future<List<Float32List>> embed(List<String> texts) async {
    final result = await _ask(texts, count: false);
    return [
      for (final t in result as List)
        Float32List.view((t as TransferableTypedData).materialize()),
    ];
  }

  @override
  Future<List<int>> countTokens(List<String> texts) async =>
      (await _ask(texts, count: true) as List).cast<int>();

  Future<Object?> _ask(List<String> texts, {required bool count}) async {
    final id = _next++;
    final reply = _responses.firstWhere(
      (m) => m is (int, Object?) && m.$1 == id,
    );
    _requests.send((id, texts, count));
    final (_, Object? result) = await reply as (int, Object?);
    if (result is String) throw StateError(result);
    return result;
  }

  @override
  Future<void> close() async => _isolate.kill(priority: Isolate.immediate);

  static Future<void> _main((SendPort, String, int) args) async {
    final (reply, directory, maxTokens) = args;
    final LocalEmbedder local;
    try {
      local = await LocalEmbedder.load(directory, maxTokens: maxTokens);
    } catch (e) {
      reply.send('$e');
      return;
    }
    final requests = ReceivePort();
    reply.send((requests.sendPort, local.dimension));
    await for (final message in requests) {
      final (int id, List<String> texts, bool count) =
          message as (int, List<String>, bool);
      try {
        reply.send((
          id,
          count
              ? [for (final t in texts) local.countOne(t)]
              : [
                for (final t in texts)
                  TransferableTypedData.fromList([local.embedOne(t)]),
              ],
        ));
      } catch (e) {
        reply.send((id, '$e'));
      }
    }
  }
}
