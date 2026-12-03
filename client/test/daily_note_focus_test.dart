import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Opening the note of today (FR-4.11) leaves the caret under its title.
late Database db;

Future<void> _block(
  String id,
  String type,
  String content, {
  String? parent,
  double order = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parent,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
  });
}

Future<void> _settle(WidgetTester tester, {int rounds = 20}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The text of the field with the focus, with `|` where the caret is.
String? _caret(WidgetTester tester) {
  for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
    if (!field.focusNode!.hasFocus) continue;
    final controller = field.controller!;
    final selection = controller.selection;
    if (!selection.isCollapsed) return 'selection $selection';
    return '${selection.textBefore(controller.text)}|'
        '${selection.textAfter(controller.text)}';
  }
  return null;
}

/// Opens the note of today as Ctrl/Cmd+D does.
Future<void> _openToday(WidgetTester tester) async {
  final navigation = NavigationService(HomeStateManager());
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder:
            (context) => TextButton(
              onPressed: () => navigation.openDailyNote(context),
              child: const Text('today'),
            ),
      ),
    ),
  );
  await tester.tap(find.text('today'));
  await _settle(tester);
  // On a loaded machine the note takes longer to be made and opened.
  for (var i = 0; i < 20 && _caret(tester) == null; i++) {
    await _settle(tester, rounds: 5);
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

List<String> _fields(WidgetTester tester) => [
  for (final f in tester.widgetList<TextField>(find.byType(TextField)))
    f.controller!.text,
];

/// Today's note, already there, with these blocks under its title.
Future<void> _existing(List<(String, String)> body) async {
  final key = DailyNoteService.dayKey(DateTime.now());
  await _block('n', 'note', key);
  await _block('t', 'heading1', key, parent: 'n', order: 0);
  for (var i = 0; i < body.length; i++) {
    await _block('b$i', body[i].$1, body[i].$2, parent: 'n', order: i + 1.0);
  }
  await db.insert('block_property', {
    'id': 'p',
    'block_id': 'n',
    'key': 'daily',
    'value': key,
    'created_at': 1,
    'updated_at': 1,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // No file is read: the picture of a test is missing.
    AttachmentStore.instance = AttachmentStore('/nowhere');
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  // On desktop a field that gains the focus may select its whole text.
  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('a new daily note is ready to write under its title', (
    tester,
  ) async {
    await _openToday(tester);
    expect(_fields(tester), hasLength(2));
    expect(_caret(tester), '|');
    tester.testTextInput.enterText('hello');
    await tester.pump();
    expect(_fields(tester)[1], 'hello');
    await _close(tester);
  }, variant: desktop);

  testWidgets('a filled daily note: caret at the end of the second line', (
    tester,
  ) async {
    await tester.runAsync(
      () => _existing([('paragraph', 'first'), ('paragraph', 'second')]),
    );
    await _openToday(tester);
    expect(_caret(tester), 'first|');
    expect(_fields(tester).skip(1), ['first', 'second']);
    await _close(tester);
  }, variant: desktop);

  testWidgets('with a daily template, its first line has the caret', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _block('tpl', 'note', 'Day');
      await _block('tpl-t', 'heading1', 'Day', parent: 'tpl', order: 0);
      await _block('tpl-1', 'heading2', 'Plan', parent: 'tpl');
      await _block('tpl-2', 'paragraph', '', parent: 'tpl', order: 2);
      await TemplateService.instance.setDailyTemplate('tpl');
    });
    await _openToday(tester);
    expect(_caret(tester), 'Plan|');
    await _close(tester);
  }, variant: desktop);

  testWidgets('a note with only a title gets a line, which is saved', (
    tester,
  ) async {
    await tester.runAsync(() => _existing([]));
    await _openToday(tester);
    expect(_fields(tester), hasLength(2));
    expect(_caret(tester), '|');
    // The save after the pause (FR-3.18).
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await tester.runAsync(() async {
      final blocks = await BlockDatabase.instance.getBlocksByNoteId('n');
      expect(blocks.map((b) => b.type.name), ['heading1', 'paragraph']);
    });
    await _close(tester);
  }, variant: desktop);

  testWidgets('a picture under the title is skipped', (tester) async {
    await tester.runAsync(
      () => _existing([
        ('image', 'attachments/none.png'),
        ('paragraph', 'after'),
      ]),
    );
    await _openToday(tester);
    expect(_caret(tester), 'after|');
    await _close(tester);
  }, variant: desktop);
}
