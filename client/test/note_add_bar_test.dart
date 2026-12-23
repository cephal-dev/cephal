import 'dart:io';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/photo_capture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The buttons under a note: a photo of the library, a photo taken, a
/// dictation (FR-3.15, FR-9.7).
late Database db;
late Directory dir;

class _Camera extends ImagePickerPlatform {
  String? photo;
  PlatformException? error;
  ImageSource? asked;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    asked = source;
    if (error case final e?) throw e;
    return photo == null ? null : XFile(photo!);
  }

  /// The photos chosen in the library, else [photo].
  List<String>? several;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    asked = ImageSource.gallery;
    if (error case final e?) throw e;
    return [
      for (final path in several ?? [if (photo != null) photo!]) XFile(path),
    ];
  }

  @override
  Future<LostDataResponse> getLostData() async =>
      photo == null
          ? LostDataResponse.empty()
          : LostDataResponse(
            file: XFile(photo!),
            files: several?.map(XFile.new).toList(),
            type: RetrieveType.image,
          );
}

final _choose = find.byKey(const ValueKey('editor-choose-photo'));
final _take = find.byKey(const ValueKey('editor-take-photo'));
final _voice = find.byKey(const ValueKey('editor-voice'));

Future<BlockNode> _open(
  WidgetTester tester, {
  List<String> lines = const ['a line', ''],
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final note = blockNode('n', BlockType.note, 'Plan', 0);
  note.children!
    ..add(blockNode('t', BlockType.heading1, 'Plan', 0, parentId: 'n'))
    ..addAll([
      for (final (i, line) in lines.indexed)
        blockNode('p$i', BlockType.paragraph, line, i + 1, parentId: 'n'),
    ]);
  await tester.runAsync(() async {
    await insertBlock(db, 'n', 'note', 'Plan');
    await insertBlock(db, 't', 'heading1', 'Plan', parentId: 'n', order: 0);
    for (final (i, line) in lines.indexed) {
      await insertBlock(
        db,
        'p$i',
        'paragraph',
        line,
        parentId: 'n',
        order: i + 1,
      );
    }
  });
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: note),
    ),
  );
  await settle(tester);
  return note;
}

Future<void> _tap(WidgetTester tester, Finder button) async {
  await tester.tap(button);
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late _Camera camera;
  late ImagePickerPlatform before;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal-note-add-');
    AttachmentStore.instance = AttachmentStore('${dir.path}/data');
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    before = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = camera = _Camera();
    PhotoCapture.availableForTesting = true;
  });

  tearDown(() async {
    PhotoCapture.availableForTesting = null;
    ImagePickerPlatform.instance = before;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
    }
  });

  String shot() {
    final file = File('${dir.path}/image_picker_4F2A.jpg')
      ..writeAsBytesSync(const [1, 2, 3]);
    return file.path;
  }

  List<BlockType> types(BlockNode note) => [
    for (final b in note.children!) b.type,
  ];

  testWidgets('three buttons in a row, in the middle, right above the '
      'keyboard', (tester) async {
    await _open(tester);
    for (final keyboard in [0.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await settle(tester);
      final row = [
        for (final b in [_choose, _take, _voice]) tester.getRect(b),
      ];
      expect({for (final r in row) r.center.dy}, hasLength(1));
      expect(row[1].center.dx, 195, reason: 'the middle of the screen');
      expect(row[1].left, greaterThan(row[0].right));
      expect(row[2].left - row[1].right, row[1].left - row[0].right);
      expect(row[0].bottom, inInclusiveRange(830 - keyboard, 844 - keyboard));
    }
    await closeApp(tester);
  });

  for (final (name, button, source) in [
    ('taken', _take, ImageSource.camera),
    ('chosen', _choose, ImageSource.gallery),
  ]) {
    testWidgets('a photo $name goes where the caret is, and the writing goes '
        'on after it', (tester) async {
      camera.photo = shot();
      final note = await _open(tester);
      await tester.tap(find.byType(EditableText).last);
      await settle(tester);
      await tester.tap(button);
      await settleUntil(tester, () => types(note).contains(BlockType.image));
      await settle(tester);
      expect(camera.asked, source);
      // In the place of the empty line, with one after it.
      expect(types(note), [
        BlockType.heading1,
        BlockType.paragraph,
        BlockType.image,
        BlockType.paragraph,
      ]);
      final reference = note.children![2].blockContent.content!;
      expect(reference, matches(r'/Photo [\d-]+ [\d-]+\.jpg$'));
      expect(AttachmentStore.instance.has(reference), isTrue);
      expect(dir.listSync().whereType<File>(), isEmpty);
      final focused = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .where((f) => f.focusNode.hasFocus);
      expect(focused.single.controller.text.trim(), isNot('a line'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('photo_capture.note'), isNull);
      await closeApp(tester);
    });
  }

  testWidgets('several photos chosen at once all go in, in their order; one '
      'that cannot be read does not keep the others out', (tester) async {
    camera.several = [
      for (var i = 0; i < 3; i++)
        if (i == 1)
          '${dir.path}/gone.jpg'
        else
          (File('${dir.path}/pick$i.jpg')..writeAsBytesSync([9, 9, i])).path,
    ];
    final note = await _open(tester, lines: const ['first', 'last']);
    await tester.tap(find.byType(EditableText).at(1));
    await settle(tester);
    await tester.tap(_choose);
    await settleUntil(
      tester,
      () => types(note).where((t) => t == BlockType.image).length == 2,
    );
    await settleUntil(
      tester,
      () => find.textContaining('2 added').evaluate().isNotEmpty,
    );
    // Both between the two lines.
    final all = [for (final b in note.children!) b];
    final images = [
      for (final (i, b) in all.indexed)
        if (b.type == BlockType.image) i,
    ];
    expect(all.first.type, BlockType.heading1);
    expect(all[1].blockContent.content, 'first');
    expect(
      all.indexWhere((b) => b.blockContent.content == 'last'),
      greaterThan(images.last),
    );
    final bytes = [
      for (final i in images)
        File(
          AttachmentStore.instance.resolve(all[i].blockContent.content!),
        ).readAsBytesSync().last,
    ];
    expect(bytes, [0, 2]);
    await closeApp(tester);
  });

  testWidgets('none taken, or the camera refused: the note stays as it is', (
    tester,
  ) async {
    final note = await _open(tester);
    await _tap(tester, _take);
    expect(types(note), hasLength(3));
    expect(find.byType(SnackBar), findsNothing);
    camera.error = PlatformException(code: 'camera_access_denied');
    await _tap(tester, _take);
    expect(find.textContaining('may not use the camera'), findsOneWidget);
    expect(types(note), hasLength(3));
    await closeApp(tester);
  });

  testWidgets('a computer has no camera: a picture and the microphone', (
    tester,
  ) async {
    PhotoCapture.availableForTesting = false;
    await _open(tester, size: const Size(1200, 800));
    expect(_take, findsNothing);
    final (choose, voice) = (tester.getRect(_choose), tester.getRect(_voice));
    expect((choose.left + voice.right) / 2, closeTo(600, 1));
    await closeApp(tester);
  });

  testWidgets('a small phone with its keyboard up: nothing overflows', (
    tester,
  ) async {
    await _open(tester, size: const Size(320, 568));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(_voice).bottom, lessThanOrEqualTo(308));
    await closeApp(tester);
  });

  test('a photo taken while Android had ended the app goes at the end of its '
      'note, or to the Inbox when that one is gone', () async {
    await insertBlock(db, 'n', 'note', 'Plan');
    await insertBlock(db, 't', 'heading1', 'Plan', parentId: 'n', order: 0);
    camera.photo = shot();
    SharedPreferences.setMockInitialValues({'photo_capture.note': 'n'});
    Future<List<Object?>> photosOf(String id) async => [
      for (final row in await db.query(
        'block',
        where: "parent_id = ? AND type = 'image'",
        whereArgs: [id],
      ))
        row['id'],
    ];
    expect(await PhotoCapture.recover(), (added: 1, failed: 0));
    expect(await photosOf('n'), hasLength(1));
    camera.photo = shot();
    expect(await PhotoCapture.recover(), (
      added: 0,
      failed: 0,
    ), reason: 'only once');

    SharedPreferences.setMockInitialValues({'photo_capture.note': 'gone'});
    camera.several = [
      for (var i = 0; i < 2; i++)
        (File('${dir.path}/lost$i.jpg')..writeAsBytesSync([7, i])).path,
    ];
    expect(await PhotoCapture.recover(), (added: 2, failed: 0));
    expect(await photosOf(await CaptureService().ensureInbox()), hasLength(2));
  });
}
