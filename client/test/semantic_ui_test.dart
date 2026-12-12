import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/components/related_notes_panel.dart';
import 'package:Cephal/components/search_results.dart';
import 'package:Cephal/components/semantic_settings.dart';
import 'package:Cephal/editor/widgets/link_search_overlay.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/hybrid_search.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'semantic_index_test.dart' show BagOfWords;

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: Scaffold(body: child),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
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

  testWidgets('turning it on asks first, with the size and where from', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('cephal_model'),
    );
    final index = SemanticIndex()..store = ModelStore(dir!.path);
    await tester.pumpWidget(_app(SemanticSettings(index: index)));
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('semantic-switch')));
    await _settle(tester);
    expect(find.textContaining('65 MB'), findsOneWidget);
    expect(find.textContaining('huggingface.co'), findsOneWidget);

    // Cancelled: nothing downloaded, still off.
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    expect(index.enabled, isFalse);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const ValueKey('semantic-switch')))
          .value,
      isFalse,
    );
    await tester.runAsync(() => dir.delete(recursive: true));
  });

  testWidgets(
    'a new model removes the old one and its vectors, and says so (FR-7.8)',
    (tester) async {
      // Semantic search was on with bge-micro.
      SharedPreferences.setMockInitialValues({SemanticIndex.prefsKey: true});
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('cephal_model'),
      );
      final old = File('${dir!.path}/models/bge-micro-v2/model.safetensors');
      Future<void> addVector() async {
        await db.insert('block', {
          'id': 'p1',
          'type': 'paragraph',
          'order': 1.0,
          'created_at': 0,
          'updated_at': 0,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await db.insert('block_embedding', {
          'block_id': 'p1',
          'note_id': 'n1',
          'hash': 1,
          'scale': 1.0,
          'vector': Uint8List(384),
          'updated_at': 0,
        });
      }

      await tester.runAsync(() async {
        await old.create(recursive: true);
        await old.writeAsString('weights');
        await addVector();
      });
      expect(
        await tester.runAsync(() => db.query('block_embedding')),
        hasLength(1),
      );
      final index = SemanticIndex()..store = ModelStore(dir.path);
      await tester.runAsync(index.init);

      expect(old.parent.existsSync(), isFalse);
      expect(await tester.runAsync(() => db.query('block_embedding')), isEmpty);
      expect(index.enabled, isFalse);
      expect(index.modelChanged, isTrue);
      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(prefs!.getString(SemanticIndex.modelKey), SemanticIndex.version);

      await tester.pumpWidget(_app(SemanticSettings(index: index)));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('semantic-model-changed')),
        findsOneWidget,
      );

      // The next start keeps the vectors of the same model.
      await tester.runAsync(addVector);
      final again = SemanticIndex()..store = ModelStore(dir.path);
      await tester.runAsync(again.init);
      expect(
        await tester.runAsync(() => db.query('block_embedding')),
        hasLength(1),
      );
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );

  testWidgets('one list of notes, each saying how it was found', (
    tester,
  ) async {
    SearchResult hit(String note, String title, String text) => SearchResult(
      blockId: '$note-1',
      blockType: 'paragraph',
      content: text,
      noteId: note,
      noteTitle: title,
    );
    SemanticMatch near(String note, String title, String text, double s) =>
        SemanticMatch(
          noteId: note,
          noteTitle: title,
          blockId: '$note-2',
          blockText: text,
          similarity: s,
        );
    final fused = HybridSearch.fuse(
      [hit('a', 'Bread', 'a hot oven'), hit('b', 'Kitchen', 'oven cleaning')],
      [
        near('a', 'Bread', 'bake at 250 degrees', 0.81),
        near('c', 'Pizza', 'wood-fired dough', 0.77),
      ],
    );
    SearchResult? opened;
    await tester.pumpWidget(
      _app(
        CephalSearchResults(
          isSearching: false,
          query: 'oven',
          results: const [],
          hybridResults: fused,
          onTap: (r) => opened = r,
        ),
      ),
    );
    // Found both ways first, then words, then meaning.
    final titles = [
      for (final t in tester.widgetList<ListTile>(find.byType(ListTile)))
        ((t.title as Text).data),
    ];
    expect(titles, ['Bread', 'Kitchen', 'Pizza']);
    expect(find.text('Words + meaning'), findsOneWidget);
    expect(find.text('Words'), findsOneWidget);
    expect(find.text('Meaning · 77 %'), findsOneWidget);
    expect(find.text('a hot oven'), findsOneWidget);
    expect(find.text('Closest passage: wood-fired dough'), findsOneWidget);

    await tester.tap(find.text('Pizza'));
    expect(opened!.noteId, 'c');
    expect(opened!.blockId, 'c-2');
  });

  testWidgets('a note shows its related notes once it has a vector', (
    tester,
  ) async {
    Future<void> row(
      String id,
      String? parent,
      String type,
      String text,
    ) async {
      await db.insert('block', {
        'id': id,
        'parent_id': parent,
        'type': type,
        'order': 0,
        'created_at': 1,
        'updated_at': 1,
      });
      await db.insert('block_content', {
        'id': 'c-$id',
        'block_id': id,
        'content': text,
        'created_at': 1,
        'updated_at': 1,
      });
    }

    // Made out of the test's fake clock, where its futures would never end.
    late SemanticIndex index;
    await tester.runAsync(() async {
      index = SemanticIndex(pause: Duration.zero)..useEmbedder(BagOfWords());
      await row('a', null, 'note', 'Bread');
      await row('a1', 'a', 'paragraph', 'bake bread flour water oven salt');
      await row('b', null, 'note', 'Pizza');
      await row('b1', 'b', 'paragraph', 'pizza flour water oven salt');
      await row('c', null, 'note', 'Stars');
      await row('c1', 'c', 'paragraph', 'telescope galaxy neutron');
      await index.update();
    });

    String? opened;
    await tester.pumpWidget(
      _app(
        RelatedNotesPanel(
          noteId: 'a',
          index: index,
          onOpenNote: (id) => opened = id,
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('related-notes')), findsOneWidget);
    await tester.tap(find.textContaining('Related notes'));
    await _settle(tester);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('Stars'), findsNothing);
    await tester.tap(find.text('Pizza'));
    expect(opened, 'b');
  });

  testWidgets(
    'typing a link offers notes close in meaning, inserted only on a tap',
    (tester) async {
      Future<void> row(
        String id,
        String? parent,
        String type,
        String text,
      ) async {
        await db.insert('block', {
          'id': id,
          'parent_id': parent,
          'type': type,
          'order': 0,
          'created_at': 1,
          'updated_at': 1,
        });
        await db.insert('block_content', {
          'id': 'c-$id',
          'block_id': id,
          'content': text,
          'created_at': 1,
          'updated_at': 1,
        });
      }

      late SemanticIndex index;
      await tester.runAsync(() async {
        index = SemanticIndex(pause: Duration.zero)..useEmbedder(BagOfWords());
        await row('a', null, 'note', 'Bread');
        await row('a1', 'a', 'paragraph', 'bake bread flour water oven salt');
        await row('b', null, 'note', 'Pizza');
        await row('b1', 'b', 'paragraph', 'pizza flour water oven salt');
        await index.update();
      });

      String? chosen;
      await tester.pumpWidget(
        _app(
          LinkSearchOverlay(
            query: 'flour water oven salt',
            excludeNoteId: 'a',
            index: index,
            onSelect: (title) => chosen = title,
            onDismiss: () {},
          ),
        ),
      );
      await _settle(tester);
      // No title holds these words: only the semantic section has notes.
      expect(find.text('Close in meaning'), findsOneWidget);
      expect(find.byKey(const ValueKey('semantic-link-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('semantic-link-a')), findsNothing);
      expect(chosen, isNull);
      await tester.tap(find.byKey(const ValueKey('semantic-link-b')));
      expect(chosen, 'Pizza');
    },
  );
}
