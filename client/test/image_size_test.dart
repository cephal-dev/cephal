import 'dart:io';
import 'dart:ui' as ui;

import 'package:Cephal/components/swipe_back.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/widgets/resizable_image.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The size of an image in a note (FR-3.33).
late Database db;
late Directory dir;

const _reference = 'attachments/i/photo.png';

/// A photo of [width] × [height] in the attachments.
Future<void> _photo(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF336699));
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(AttachmentStore.instance.resolve(_reference));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(png!.buffer.asUint8List());
}

Future<void> _open(WidgetTester tester, {required Size size}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final note = blockNode('n', BlockType.note, 'Trip', 0);
  note.children!.addAll([
    blockNode('t', BlockType.heading1, 'Trip', 0, parentId: 'n'),
    blockNode('i', BlockType.image, _reference, 1, parentId: 'n'),
    blockNode('p', BlockType.paragraph, 'By the sea', 2, parentId: 'n'),
  ]);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: Text('Home')),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute<void>(builder: (_) => Editor(node: note)));
  await settleUntil(
    tester,
    () =>
        find.byType(RawImage).evaluate().isNotEmpty &&
        tester.widget<RawImage>(find.byType(RawImage)).image != null,
  );
  await settle(tester);
}

double _width(WidgetTester tester) =>
    tester.getSize(find.byType(RawImage)).width;

/// The width of the text, the most an image takes.
double _room(WidgetTester tester) =>
    tester.getSize(find.byType(ResizableImage)).width;

Future<String?> _saved(WidgetTester tester) async => tester.runAsync<String?>(
  () => BlockPropertyDatabase.getValue(
    db,
    'i',
    BlockPropertyDatabase.keyImageWidth,
  ),
);

Future<void> _choose(WidgetTester tester, int size) async {
  await tester.tap(find.byKey(ResizableImage.sizeKey));
  await settle(tester);
  await tester.tap(find.byKey(ValueKey('image-size-$size')));
  await settle(tester);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pageBack();
  await settleUntil(tester, () => find.byType(Editor).evaluate().isEmpty);
}

void main() {
  sqfliteFfiInit();
  const phone = Size(390, 844);
  const computer = Size(1100, 900);
  final grip = find.byKey(ResizableImage.gripKey);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_size_');
    AttachmentStore.instance = AttachmentStore('${dir.path}/data');
    imageCache.clear();
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    await insertBlock(db, 'n', 'note', 'Trip');
    await insertBlock(db, 't', 'heading1', 'Trip', parentId: 'n', order: 0);
    await insertBlock(db, 'i', 'image', _reference, parentId: 'n');
    await insertBlock(
      db,
      'p',
      'paragraph',
      'By the sea',
      parentId: 'n',
      order: 2,
    );
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await dir.delete(recursive: true);
  });

  testWidgets('a size of the list: drawn, saved, there again, and the full '
      'width forgets it', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.runAsync(() => _photo(2000, 3000));
    await _open(tester, size: phone);
    final room = _room(tester);
    expect(_width(tester), closeTo(room, 1));
    await _choose(tester, 50);
    expect(_width(tester), closeTo(room / 2, 1));
    // The buttons are beside it, not over it.
    expect(
      tester.getTopLeft(find.byKey(ResizableImage.sizeKey)).dx,
      greaterThan(tester.getTopRight(find.byType(RawImage)).dx),
    );
    await _leave(tester);
    expect(await _saved(tester), '50');

    await _open(tester, size: phone);
    expect(_width(tester), closeTo(room / 2, 1));
    await _choose(tester, 100);
    expect(_width(tester), closeTo(room, 1));
    await _leave(tester);
    expect(await _saved(tester), isNull);
    await closeApp(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('its grip dragged under a finger, without closing the note', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.runAsync(() => _photo(2000, 1000));
    await _open(tester, size: phone);
    final room = _room(tester);
    await _choose(tester, 25);
    expect(find.byType(SwipeBack), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(grip));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    // Further than a swipe back takes.
    await gesture.moveBy(Offset(room * 0.4, 0));
    await tester.pump();
    expect(find.byKey(ResizableImage.labelKey), findsOneWidget);
    final during = _width(tester);
    expect(during, greaterThan(room * 0.55));
    await gesture.up();
    await settle(tester);
    expect(find.byType(Editor), findsOneWidget);
    expect(find.byKey(ResizableImage.labelKey), findsNothing);
    expect(_width(tester), closeTo(during, 1));
    await _leave(tester);
    expect(int.parse((await _saved(tester))!), closeTo(during / room * 100, 1));
    await closeApp(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on a computer the grip shows under the mouse; to the end, it is '
      'the full width again; never less than a tenth', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await tester.runAsync(() => _photo(3000, 1500));
    await _open(tester, size: computer);
    expect(grip, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(RawImage)));
    await tester.pump();
    expect(grip, findsOneWidget);
    await mouse.moveTo(tester.getCenter(grip));
    await mouse.down(tester.getCenter(grip));
    await mouse.moveBy(const Offset(-40, 0));
    await tester.pump();
    await mouse.moveBy(const Offset(-3000, 0));
    await tester.pump();
    final room = _room(tester);
    expect(_width(tester), closeTo(room / 10, 1));
    await mouse.moveBy(const Offset(6000, 0));
    await mouse.up();
    await settle(tester);
    expect(_width(tester), closeTo(room, 1));
    await mouse.removePointer();
    await _leave(tester);
    expect(await _saved(tester), isNull);
    await closeApp(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a small image is never enlarged', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await tester.runAsync(() => _photo(120, 80));
    await _open(tester, size: computer);
    expect(_width(tester), 120);
    await _choose(tester, 75);
    expect(_width(tester), 120);
    await closeApp(tester);
    debugDefaultTargetPlatformOverride = null;
  });
}
