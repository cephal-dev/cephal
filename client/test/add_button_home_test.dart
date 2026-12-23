import 'dart:io';

import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/photo_capture.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The list of the add button on the home screen (FR-4.5): a photo, a file
/// and a voice note go into the folder shown.
late Database db;
late Directory dir;

/// A camera that gives [photo], or fails with [error].
class _Camera extends ImagePickerPlatform {
  String? photo;
  PlatformException? error;
  ImageSource? asked;
  ImagePickerOptions? options;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    asked = source;
    this.options = options;
    if (error case final e?) throw e;
    return photo == null ? null : XFile(photo!);
  }

  @override
  Future<LostDataResponse> getLostData() async =>
      photo == null
          ? LostDataResponse.empty()
          : LostDataResponse(file: XFile(photo!), type: RetrieveType.image);
}

class _AndroidPicker extends ImagePickerAndroid {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => null;
}

class _Files extends MediaPickerService {
  _Files(this.path);

  final String? path;

  @override
  Future<String?> pickFile() async => path;
}

/// The home screen of a phone showing the folder "Work"; its id.
Future<String> _open(WidgetTester tester, {String? file}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  late String work;
  await tester.runAsync(() async {
    work = await addBlock(BlockType.folder, 'Work', null);
    manager = HomeStateManager();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await manager.openFolderById(work);
  });
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider.value(value: manager),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
        Provider(create: (_) => NavigationService(manager)),
        Provider(create: (_) => ShareHandlerService()),
        Provider<MediaPickerService>(create: (_) => _Files(file)),
        ChangeNotifierProvider(create: (_) => AutoBackupService.forApp()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: HomePage(),
      ),
    ),
  );
  await settle(tester);
  return work;
}

/// Chooses [label] in the list and waits for the message at its end; none
/// comes when [silent].
Future<void> _choose(
  WidgetTester tester,
  String label, {
  bool silent = false,
}) async {
  await tester.longPress(find.byKey(const ValueKey('fab-add')));
  await settle(tester);
  await tester.tap(find.text(label));
  await settle(tester);
  if (silent) return settle(tester, rounds: 30);
  // Files are copied: how long it takes depends on the machine.
  await settleUntil(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
}

/// The type and content of what is in [folder] (null = root).
Future<List<(String, String)>> _in(String? folder) async => [
  for (final r in await db.rawQuery(
    'SELECT b.type, c.content FROM block b JOIN block_content c '
    'ON c.block_id = b.id WHERE b.parent_id IS ?',
    [folder],
  ))
    (r['type'] as String, r['content'] as String? ?? ''),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late _Camera camera;
  late ImagePickerPlatform before;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal-add-test-');
    AttachmentStore.instance = AttachmentStore('${dir.path}/data');
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    before = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = camera = _Camera();
    PhotoCapture.availableForTesting = true;
    AddButtonSettings.instance.reset();
    await AddButtonSettings.instance.setLongPress(AddButtonLongPress.actions);
  });

  tearDown(() async {
    AddButtonSettings.instance.reset();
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

  testWidgets('a photo taken is an image of the folder shown', (tester) async {
    camera.photo = shot();
    final work = await _open(tester);
    await _choose(tester, 'Take a photo');

    expect(camera.asked, ImageSource.camera);
    final (type, reference) = (await tester.runAsync(() => _in(work)))!.single;
    expect(type, 'image');
    expect(reference, matches(r'/Photo \d{4}-\d\d-\d\d \d\d-\d\d-\d\d\.jpg$'));
    expect(AttachmentStore.instance.has(reference), isTrue);
    expect(find.text('Photo added to the folder shown'), findsOneWidget);
    expect(
      dir.listSync().whereType<File>(),
      isEmpty,
      reason: 'the camera\'s own copy is deleted',
    );
    await closeApp(tester);
  });

  testWidgets('no photo taken: nothing added, nothing said', (tester) async {
    final work = await _open(tester);
    await _choose(tester, 'Take a photo', silent: true);
    expect(await tester.runAsync(() => _in(work)), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await closeApp(tester);
  });

  testWidgets('a photo chosen in the library is an image of the folder shown', (
    tester,
  ) async {
    camera.photo = shot();
    final work = await _open(tester);
    await _choose(tester, 'Choose a photo');

    expect(camera.asked, ImageSource.gallery);
    expect(
      camera.options!.requestFullMetadata,
      isFalse,
      reason: 'iOS would ask for the whole library',
    );
    final (type, reference) = (await tester.runAsync(() => _in(work)))!.single;
    expect(type, 'image');
    expect(AttachmentStore.instance.has(reference), isTrue);
    expect(find.text('Photo added to the folder shown'), findsOneWidget);
    await closeApp(tester);
  });

  test('Android opens its photo picker, not the file browser', () async {
    final android = _AndroidPicker();
    ImagePickerPlatform.instance = android;
    expect(await PhotoCapture.choose(null), isNull);
    expect(android.useAndroidPhotoPicker, isTrue);
  });

  testWidgets('the camera refused says where to allow it', (tester) async {
    camera.error = PlatformException(code: 'camera_access_denied');
    await _open(tester);
    await _choose(tester, 'Take a photo');
    expect(find.textContaining('may not use the camera'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('a file chosen goes into the folder shown, by its kind', (
    tester,
  ) async {
    final pdf = File('${dir.path}/Plan.pdf')..writeAsBytesSync(const [1]);
    final work = await _open(tester, file: pdf.path);
    await _choose(tester, 'Choose a file');
    final (type, reference) = (await tester.runAsync(() => _in(work)))!.single;
    expect(type, 'document');
    expect(reference, endsWith('/Plan.pdf'));
    expect(pdf.existsSync(), isTrue, reason: 'the user\'s file stays');
    await closeApp(tester);
  });

  test('a photo taken while Android had ended the app is found again: in its '
      'folder, or in the Inbox when that one is gone', () async {
    final work = await addBlock(BlockType.folder, 'Work', null);
    camera.photo = shot();
    expect(await PhotoCapture.recover(), isNull, reason: 'none was asked');

    SharedPreferences.setMockInitialValues({'photo_capture.folder': work});
    expect(await PhotoCapture.recover(), isNotNull);
    expect((await _in(work)).single.$1, 'image');

    camera.photo = shot();
    expect(await PhotoCapture.recover(), isNull, reason: 'only once');

    SharedPreferences.setMockInitialValues({'photo_capture.folder': 'gone'});
    expect(await PhotoCapture.recover(), isNotNull);
    final inbox = await CaptureService().ensureInbox();
    expect((await _in(inbox)).single.$1, 'image');
  });

  test('a voice note goes to the root when it is what shows', () async {
    final wav = File('${dir.path}/a.wav')..writeAsBytesSync(const [1]);
    await VoiceNoteService.create(
      wavPath: wav.path,
      title: 'Here',
      inbox: false,
    );
    expect(await _in(null), [('note', 'Here')]);
  });
}
