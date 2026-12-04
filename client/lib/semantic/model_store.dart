import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// One file of the model, pinned by its checksum.
class ModelFile {
  const ModelFile(this.name, this.url, this.bytes, this.sha256);

  final String name;
  final String url;
  final int bytes;
  final String sha256;
}

/// Where bge-micro lives on the device, and its download (FR-7.8). The model
/// is not in the app: it is fetched once, when the user turns the semantic
/// features on and agrees to the download. It is the only network use of
/// those features, and nothing is sent: the files are only read.
class ModelStore {
  ModelStore(this.baseDir, {this.name = modelName, this.modelFiles = files});

  /// The folder of the model under `models/`.
  final String name;

  /// The files of the model, pinned by their checksum.
  final List<ModelFile> modelFiles;

  /// The size of this model's download.
  int get totalBytes => modelFiles.fold(0, (sum, f) => sum + f.bytes);

  /// Folder that holds `models/` (next to the database).
  final String baseDir;

  static const modelName = 'bge-micro-v2';

  /// Pinned to one commit of the model's page, so the files never change.
  static const _source =
      'https://huggingface.co/TaylorAI/bge-micro-v2/resolve/'
      '3edf6d7de0faa426b09780416fe61009f26ae589';

  static const files = [
    ModelFile(
      'model.safetensors',
      '$_source/model.safetensors',
      34785664,
      '792472b64c3ca1c725e55f6a9d2a58143d4ce6b3ffde05bf55bc8427cb3733c8',
    ),
    ModelFile(
      'vocab.txt',
      '$_source/vocab.txt',
      231508,
      '07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3',
    ),
  ];

  /// The size of the download, to tell the user before asking.
  static int get downloadBytes => files.fold(0, (sum, f) => sum + f.bytes);

  static const host = 'huggingface.co';

  String get directory => p.join(baseDir, 'models', name);

  /// Whether every file is there with its expected size.
  Future<bool> isInstalled() async {
    for (final f in modelFiles) {
      final file = File(p.join(directory, f.name));
      if (!await file.exists() || await file.length() != f.bytes) return false;
    }
    return true;
  }

  /// Fetches the files that are missing. [onProgress] gets the bytes received
  /// so far out of [totalBytes]. A file is written to a `.partial` file and
  /// only takes its name once its checksum matches. Throws [ModelDownloadException].
  Future<void> download({
    void Function(int received, int total)? onProgress,
    HttpClient? client,
  }) async {
    final http = client ?? HttpClient();
    await Directory(directory).create(recursive: true);
    var done = 0;
    try {
      for (final f in modelFiles) {
        final target = File(p.join(directory, f.name));
        if (await target.exists() && await target.length() == f.bytes) {
          done += f.bytes;
          onProgress?.call(done, totalBytes);
          continue;
        }
        final partial = File('${target.path}.partial');
        final request = await http.getUrl(Uri.parse(f.url));
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          throw ModelDownloadException('HTTP ${response.statusCode}');
        }
        final sink = partial.openWrite();
        final hashOut = _DigestSink();
        final hasher = sha256.startChunkedConversion(hashOut);
        var received = 0;
        try {
          await for (final chunk in response) {
            received += chunk.length;
            if (received > f.bytes) {
              throw const ModelDownloadException('file too large');
            }
            sink.add(chunk);
            hasher.add(chunk);
            onProgress?.call(done + received, totalBytes);
          }
        } finally {
          await sink.close();
        }
        hasher.close();
        if (received != f.bytes || hashOut.value.toString() != f.sha256) {
          await partial.delete();
          throw const ModelDownloadException('checksum mismatch');
        }
        await partial.rename(target.path);
        done += f.bytes;
      }
    } on SocketException catch (e) {
      throw ModelDownloadException('network: ${e.message}');
    } on HttpException catch (e) {
      throw ModelDownloadException('network: ${e.message}');
    } finally {
      if (client == null) http.close();
    }
  }

  /// Removes the model files.
  Future<void> delete() async {
    final dir = Directory(directory);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

class ModelDownloadException implements Exception {
  const ModelDownloadException(this.message);
  final String message;
  @override
  String toString() => 'ModelDownloadException: $message';
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
