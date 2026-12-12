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

/// Where the semantic model lives on the device, and its download (FR-7.8). The model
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

  /// granite-embedding-107m-multilingual (IBM, Apache 2.0) with its
  /// vocabulary cut to French and English by `ia/embeddings/granite_fr_en.py`
  /// (`docs/benchmarks/multilingual-models.md`). A new build takes a new
  /// name: the old folder is then deleted ([retired]).
  static const modelName = 'granite-107m-fr-en-1';

  /// A release of the Cephal repository holds the files (with their licence
  /// and how they were made); the tag never moves, and the checksums pin
  /// the bytes.
  static const _source =
      'https://github.com/cephal-dev/cephal/releases/download/'
      'model-$modelName';

  static const files = [
    ModelFile(
      'model.safetensors',
      '$_source/model.safetensors',
      62900464,
      'd16a717e62ab70db35b98235a32e6434bfa783319e26fd9147abf06d94bda99c',
    ),
    ModelFile(
      'tokenizer.json',
      '$_source/tokenizer.json',
      1981603,
      '88b356df8dffa0e069edf962aaa8fee7a8f179e4ca4ac3a07fb6356f6d00f3ba',
    ),
  ];

  /// The size of the download, to tell the user before asking.
  static int get downloadBytes => files.fold(0, (sum, f) => sum + f.bytes);

  static const host = 'github.com';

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

  /// Folders of semantic models the app no longer uses: bge-micro, English
  /// only, until granite-embedding (2026-12).
  static const retired = ['bge-micro-v2'];

  /// Deletes the folders of the [retired] models, which nothing reads.
  Future<void> deleteRetired() async {
    for (final old in retired) {
      if (old == name) continue;
      final dir = Directory(p.join(baseDir, 'models', old));
      if (await dir.exists()) await dir.delete(recursive: true);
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
