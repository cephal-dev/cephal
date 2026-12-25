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

  /// granite-embedding-97m-multilingual-r2 (IBM, Apache 2.0) with its
  /// vocabulary cut to French and English and its weights in 8 bits, by
  /// `ia/embeddings/granite_r2_fr_en.py` (`docs/semantic/MODELS.md`). A new
  /// build takes a new name: the old folder is then deleted ([retired]).
  static const modelName = 'granite-97m-r2-fr-en-1';

  /// Pinned to one commit of the model's page (with its licence and how it
  /// was made), so the files never change.
  static const _source =
      'https://huggingface.co/simpet/granite-embedding-97m-r2-fr-en/resolve/'
      'ff3fabd1d2e00db4881f4f586d2d336f2b7fe0d6';

  static const files = [
    ModelFile(
      'model.safetensors',
      '$_source/model.safetensors',
      67505668,
      '1f8a87dfe818829aecea3fa71a99264fe0fdc100babe28f6d7820b8a7bf9ad33',
    ),
    ModelFile(
      'tokenizer.json',
      '$_source/tokenizer.json',
      5679236,
      '5409df62a241a567fb30864c35fb57a7fc24dd751ffd68749240c8a84b1bc99f',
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

  /// Folders of semantic models the app no longer uses: bge-micro, English
  /// only, then the first granite-embedding.
  static const retired = ['bge-micro-v2', 'granite-107m-fr-en-1'];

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
