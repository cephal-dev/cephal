import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'n',
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: text,
      createdAt: now,
      updatedAt: now,
    ),
    children: type == BlockType.note ? [] : null,
    createdAt: now,
    updatedAt: now,
  );
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The note editor's bar on a phone (issue #116): the less used actions
/// fold into a "More" menu, nothing overflows, every action stays there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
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

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Headings, so that the outline button is shown too: the fullest bar.
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-h1', BlockType.heading2, 'First part', 1))
      ..add(_node('n-h2', BlockType.heading2, 'Second part', 2))
      ..add(_node('n-h3', BlockType.heading2, 'Third part', 3))
      ..add(_node('n-1', BlockType.paragraph, 'one word', 4));
    // A page under a home route, so the bar has its back button.
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => Editor(node: node),
                        ),
                      ),
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
  }

  for (final width in [360.0, 320.0]) {
    testWidgets('a ${width.toInt()} px screen: back and undo side by side', (
      tester,
    ) async {
      await open(tester, Size(width, 800));
      expect(tester.takeException(), isNull);
      final back = tester.getRect(find.byType(BackButton));
      final undo = tester.getRect(find.byKey(const ValueKey('undo')));
      expect(back.left, greaterThanOrEqualTo(0));
      expect(back.right, lessThanOrEqualTo(undo.left), reason: '$back $undo');
      // Every action stays inside the screen, right of the back button.
      for (final key in ['undo', 'redo', 'open-outline', 'open-find']) {
        final rect = tester.getRect(find.byKey(ValueKey(key)));
        expect(rect.left, greaterThanOrEqualTo(back.right), reason: key);
        expect(rect.right, lessThanOrEqualTo(width), reason: key);
      }
      final more = tester.getRect(find.byKey(const ValueKey('editor-more')));
      expect(more.right, lessThanOrEqualTo(width));

      // Both are tappable: a tap at the centre of each reaches that button.
      bool hits(Offset point, Finder button) {
        final target = tester.renderObject(button);
        return tester
            .hitTestOnBinding(point)
            .path
            .any((entry) => entry.target == target);
      }

      expect(hits(back.center, find.byType(BackButton)), isTrue);
      expect(hits(back.center, find.byKey(const ValueKey('undo'))), isFalse);
      expect(hits(undo.center, find.byKey(const ValueKey('undo'))), isTrue);
      expect(hits(undo.center, find.byType(BackButton)), isFalse);
    });

    testWidgets('a ${width.toInt()} px screen folds the bar into "More"', (
      tester,
    ) async {
      await open(tester, Size(width, 800));
      expect(tester.takeException(), isNull);
      expect(find.byType(BackButton), findsOneWidget);
      for (final key in ['undo', 'redo', 'open-outline', 'open-find']) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      for (final key in [
        'focus-mode',
        'open-properties',
        'open-history',
        'open-graph',
        'export-note',
        'refactor-menu',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }

      await tester.tap(find.byKey(const ValueKey('editor-more')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final l10n = AppLocalizations.of(
        tester.element(find.byKey(const ValueKey('editor-more'))),
      );
      for (final label in [
        l10n.focusModeTooltip,
        l10n.propertiesTooltip,
        l10n.historyTooltip,
        l10n.localGraphTooltip,
        l10n.exportTooltip,
        l10n.moveBlockAction,
        l10n.promoteBlockAction,
        l10n.splitNoteAction,
        l10n.mergeNoteAction,
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }

      // An action of the menu runs: focus mode hides the bar.
      await tester.tap(find.byKey(const ValueKey('more-focus-mode')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editor-more')), findsNothing);
      expect(find.byKey(const ValueKey('leave-focus-mode')), findsOneWidget);
    });
  }

  testWidgets('a large window keeps every action as a button', (
    tester,
  ) async {
    await open(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('editor-more')), findsNothing);
    for (final key in [
      'undo',
      'redo',
      'open-find',
      'focus-mode',
      'open-properties',
      'open-history',
      'open-graph',
      'export-note',
      'refactor-menu',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
  });
}
