import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/factories/id_factory.dart';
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
    DailyNoteService.instance.clearDrafts();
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

  group('a daily note is saved once something is written in it (#219)', () {
    /// Back from the note, as the back button does: the page saves first.
    Future<void> back(WidgetTester tester) async {
      tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
      await _settle(tester);
    }

    Future<List<Map<String, Object?>>> rows(String sql) => db.rawQuery(sql);

    testWidgets('left empty, nothing is saved, not even the Journal', (
      tester,
    ) async {
      await _openToday(tester);
      expect(_fields(tester), hasLength(2));
      // Past the save after a pause (FR-3.18), then back.
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester);
      await back(tester);
      expect(find.text('today'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await rows('SELECT id FROM block'), isEmpty);
        expect(await rows('SELECT id FROM block_property'), isEmpty);
      });
      await _close(tester);
    }, variant: desktop);

    testWidgets('written in, it is saved in the Journal with its day', (
      tester,
    ) async {
      await _openToday(tester);
      tester.testTextInput.enterText('hello');
      await tester.pump();
      await back(tester);
      await tester.runAsync(() async {
        final key = DailyNoteService.dayKey(DateTime.now());
        final daily = await rows(
          "SELECT block_id FROM block_property WHERE key = 'daily'",
        );
        expect(daily, hasLength(1));
        final id = daily.single['block_id'] as String;
        expect(id, IdFactory.named('daily:$key'));
        final note = (await BlockDatabase.instance.getBlockById(id))!;
        final journal = await rows(
          "SELECT block_id FROM block_property WHERE key = 'system' "
          "AND value = 'journal'",
        );
        expect(note.parentId, journal.single['block_id']);
        final blocks = await BlockDatabase.instance.getBlocksByNoteId(id);
        expect(blocks.map((b) => b.type.name), ['heading1', 'paragraph']);
        final texts = await rows(
          'SELECT content FROM block_content WHERE block_id IN '
          "('${blocks[0].id}', '${blocks[1].id}') ORDER BY content",
        );
        expect(texts.map((r) => r['content']), [key, 'hello']);
      });
      // Opened again, the same note.
      await _openToday(tester);
      expect(_fields(tester), [
        DailyNoteService.dayKey(DateTime.now()),
        'hello',
      ]);
      await _close(tester);
    }, variant: desktop);

    test('a title of its own is worth keeping, spaces are not', () async {
      final id = await DailyNoteService.instance.open(
        now: DateTime(2026, 12, 16),
      );
      final draft = DailyNoteService.instance.draftOf(id)!;
      final note = draft.node();
      expect(draft.worthKeeping(note), isFalse);
      note.children![1].blockContent.content = '  ';
      expect(draft.worthKeeping(note), isFalse);
      note.children![0].blockContent.content = 'Holidays';
      expect(draft.worthKeeping(note), isTrue);
      expect(await rows('SELECT id FROM block'), isEmpty);
    });
  });
}
