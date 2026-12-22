import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/services/ocr_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Reads what [read] says, and counts how many times it was asked.
class _FakeOcr implements OcrService {
  _FakeOcr(this.read);

  final Future<String> Function() read;
  int asked = 0;

  @override
  Future<OcrResult> recognizeFromFile(
    String imagePath, {
    List<String> languages = const [],
  }) async {
    asked++;
    return OcrResult(text: await read(), blocks: const []);
  }

  @override
  Future<void> dispose() async {}
}

/// An image whose reading stops the app is not read at every start (#259).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;
  late Directory dir;
  late String image;

  Future<Map<String, Object?>> starts() async {
    final prefs = await SharedPreferences.getInstance();
    return jsonDecode(prefs.getString(MediaIndexer.startsKey) ?? '{}')
        as Map<String, Object?>;
  }

  /// What an app stopped [times] times while reading [image] leaves behind.
  void stopped(int times) => SharedPreferences.setMockInitialValues({
    MediaIndexer.startsKey: jsonEncode({image: times}),
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    dir = await Directory.systemTemp.createTemp('media_reading');
    AttachmentStore.instance = AttachmentStore(dir.path);
    final source = File(p.join(dir.path, 'photo.jpg'));
    await source.writeAsBytes([1, 2, 3]);
    final reference = await AttachmentStore.instance.import(source.path);
    image = await addBlock(BlockType.image, reference, null);
  });

  tearDown(() async {
    MediaIndexer.ocr = OcrService.new;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await dir.delete(recursive: true);
  });

  test('the start is kept while it is read, and forgotten after', () async {
    Map<String, Object?>? during;
    MediaIndexer.ocr =
        () => _FakeOcr(() async {
          during = await starts();
          return 'Ticket 42';
        });
    expect(await MediaIndexer.catchUp(pause: Duration.zero), 1);
    expect(during, {image: 1});
    expect(await starts(), isEmpty);
  });

  test('an image that stopped the app once is tried once more', () async {
    stopped(1);
    MediaIndexer.ocr = () => _FakeOcr(() async => 'Ticket 42');
    expect(await MediaIndexer.catchUp(pause: Duration.zero), 1);
    expect(await starts(), isEmpty);
  });

  test('then it is left alone', () async {
    stopped(MediaIndexer.maxStarts);
    final ocr = _FakeOcr(() async => 'Ticket 42');
    MediaIndexer.ocr = () => ocr;
    expect(await MediaIndexer.catchUp(pause: Duration.zero), 0);
    expect(ocr.asked, 0);
  });

  test('an error is not a stop: nothing is kept', () async {
    MediaIndexer.ocr =
        () => _FakeOcr(() async => throw PlatformException(code: 'unreadable'));
    expect(await MediaIndexer.catchUp(pause: Duration.zero), 0);
    expect(await starts(), isEmpty);
  });
}
