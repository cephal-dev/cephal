import 'package:Cephal/components/note_outline_panel.dart';
import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/spell/spell_checker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'writing_comfort_test.dart' show FakeSpellBackend;
import 'support/support.dart';

late Database db;

/// A note in the database and in memory: [blocks] are (id, type, text), the
/// first one the title.
Future<BlockNode> _note(
  String id,
  List<(String, BlockType, String)> blocks,
) async {
  final now = DateTime.now();
  BlockNode node(String bid, BlockType type, String text, double order) =>
      BlockNode(
        id: bid,
        parentId: type == BlockType.note ? null : id,
        type: type,
        order: order,
        blockContent: BlockContent(
          id: 'c-$bid',
          blockId: bid,
          content: text,
          createdAt: now,
          updatedAt: now,
        ),
        children: type == BlockType.note ? [] : null,
        createdAt: now,
        updatedAt: now,
      );
  Future<void> row(
    String bid,
    String? parent,
    String type,
    String text,
    double order,
  ) async {
    await db.insert('block', {
      'id': bid,
      'parent_id': parent,
      'type': type,
      'order': order,
      'created_at': 1,
      'updated_at': 1,
    });
    await db.insert('block_content', {
      'id': 'c-$bid',
      'block_id': bid,
      'content': text,
      'created_at': 1,
      'updated_at': 1,
    });
    await SearchIndex.set(db, bid, text);
  }

  final title = blocks.first.$3;
  await row(id, null, 'note', title, 0);
  final note = node(id, BlockType.note, title, 0);
  for (var i = 0; i < blocks.length; i++) {
    final (bid, type, text) = blocks[i];
    await row(bid, id, type.name, text, i.toDouble());
    note.children!.add(node(bid, type, text, i.toDouble()));
  }
  return note;
}

/// A long note: [headings] apart, many paragraphs between them.
List<(String, BlockType, String)> _longNote(
  String prefix,
  String title,
  List<String> headings,
) => [
  ('$prefix-t', BlockType.heading1, title),
  for (var h = 0; h < headings.length; h++) ...[
    for (var i = 0; i < 12; i++)
      ('$prefix-$h-$i', BlockType.paragraph, 'Paragraph $h $i of $title'),
    ('$prefix-h$h', BlockType.heading2, headings[h]),
  ],
  for (var i = 0; i < 40; i++)
    ('$prefix-end-$i', BlockType.paragraph, 'Closing paragraph $i'),
];

/// Waits until [count] editors are open, the second one pushed by a link.
Future<void> _waitForEditors(WidgetTester tester, int count) async {
  await settleUntil(
    tester,
    () => find.byType(Editor, skipOffstage: false).evaluate().length == count,
  );
  // The page transition and the scroll to the heading.
  await tester.pumpAndSettle();
  await settle(tester, rounds: 6);
}

Future<void> _open(WidgetTester tester, BlockNode note) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: note),
    ),
  );
  await settle(tester);
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The field whose text is [text].
Finder _field(String text) =>
    find.byWidgetPredicate((w) => w is TextField && w.controller?.text == text);

CustomTextController _controller(WidgetTester tester, String text) =>
    tester.widget<TextField>(_field(text)).controller! as CustomTextController;

/// The middle of [part] of the field whose text is [text], on screen.
Offset _centerOf(WidgetTester tester, String text, String part) {
  final editable = tester.state<EditableTextState>(
    find.descendant(of: _field(text), matching: find.byType(EditableText)),
  );
  final render = editable.renderEditable;
  final start = text.indexOf(part);
  final box =
      render
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + part.length),
          )
          .first
          .toRect();
  return render.localToGlobal(box.center);
}

/// How far the editor of the page on top has scrolled.
double _scrolled(WidgetTester tester) {
  final scrollables = find.descendant(
    of: find.byType(ReorderableListView).last,
    matching: find.byType(Scrollable),
  );
  return tester.state<ScrollableState>(scrollables.first).position.pixels;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    SpellChecker.useForTesting(null);
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('a wide window shows the outline beside the note (FR-4.13)', (
    tester,
  ) async {
    // A desktop: the note opens at its top, the caret out of it.
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    _size(tester, const Size(1300, 800));
    late BlockNode note;
    await tester.runAsync(() async {
      note = await _note(
        'n',
        _longNote('n', 'Book', ['First part', 'Second part', 'Third part']),
      );
    });
    await _open(tester, note);

    expect(find.byKey(const ValueKey('note-outline')), findsOneWidget);
    expect(find.byKey(const ValueKey('open-outline')), findsNothing);
    expect(find.byKey(const ValueKey('outline-n-h0')), findsOneWidget);
    expect(_scrolled(tester), 0);

    await tester.tap(find.byKey(const ValueKey('outline-n-h1')));
    await settle(tester);
    expect(_scrolled(tester), greaterThan(0));
    // The heading is at the top of the editor, and marked as the one read.
    final top = tester.getTopLeft(find.byType(ReorderableListView)).dy;
    expect(tester.getTopLeft(_field('Second part')).dy, closeTo(top, 80));
    final row = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('outline-n-h1')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(row.color, isNot(Colors.transparent));

    await closeApp(tester);
  });

  testWidgets('the outline scrolls with the note: the heading being read stays '
      'in sight', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    _size(tester, const Size(1300, 600));
    late BlockNode note;
    await tester.runAsync(() async {
      note = await _note(
        'n',
        _longNote('n', 'Book', [for (var i = 0; i < 40; i++) 'Part $i']),
      );
    });
    await _open(tester, note);
    final panel = find.byKey(const ValueKey('note-outline'));
    ScrollPosition of(Finder inside) =>
        tester
            .state<ScrollableState>(
              find
                  .descendant(of: inside, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
    final editor = find.byType(ReorderableListView).last;
    String current() =>
        tester
            .widget<NoteOutlinePanel>(find.byType(NoteOutlinePanel))
            .outline
            .currentId ??
        '';
    void expectInSight() {
      final row = tester.getRect(find.byKey(ValueKey('outline-${current()}')));
      final box = tester.getRect(panel);
      expect(row.top, greaterThanOrEqualTo(box.top - 1), reason: current());
      expect(row.bottom, lessThanOrEqualTo(box.bottom + 1), reason: current());
    }

    expect(of(panel).pixels, 0);
    var last = 0.0;
    for (var i = 0; i < 12; i++) {
      of(editor).jumpTo(of(editor).pixels + 700);
      await settle(tester);
      // Before the first heading there is none.
      if (i > 0 || current().isNotEmpty) expectInSight();
      expect(of(panel).pixels, greaterThanOrEqualTo(last));
      last = of(panel).pixels;
    }
    expect(last, greaterThan(100));

    // The outline scrolled by hand stays there while the same part is read.
    of(panel).jumpTo(0);
    await settle(tester);
    expect(of(panel).pixels, 0);

    of(editor).jumpTo(0);
    await settle(tester);
    expect(current(), isIn(['', 'n-h0']));
    expect(of(panel).pixels, 0);
    await closeApp(tester);
  });

  testWidgets('a narrow window opens the outline from the bar', (tester) async {
    _size(tester, const Size(480, 900));
    late BlockNode note;
    await tester.runAsync(() async {
      note = await _note('n', _longNote('n', 'Book', ['One', 'Two', 'Three']));
    });
    await _open(tester, note);

    expect(find.byKey(const ValueKey('note-outline')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('open-outline')));
    await settle(tester);
    expect(find.byKey(const ValueKey('note-outline')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('outline-n-h2')));
    await settle(tester);
    expect(find.byKey(const ValueKey('note-outline')), findsNothing);
    expect(_scrolled(tester), greaterThan(0));

    await closeApp(tester);
  });

  testWidgets('two headings make no outline', (tester) async {
    _size(tester, const Size(1300, 800));
    late BlockNode note;
    await tester.runAsync(() async {
      note = await _note('n', _longNote('n', 'Book', ['One', 'Two']));
    });
    await _open(tester, note);
    expect(find.byKey(const ValueKey('note-outline')), findsNothing);
    await closeApp(tester);
  });

  testWidgets('[[Note#Heading]] opens the note at the heading (FR-5.15)', (
    tester,
  ) async {
    _size(tester, const Size(800, 900));
    late BlockNode a;
    await tester.runAsync(() async {
      await _note('b', _longNote('b', 'Bee', ['Early', 'Middle', 'Late']));
      a = await _note('a', [
        ('a-t', BlockType.heading1, 'Ant'),
        ('a-1', BlockType.paragraph, 'Go to [[Bee#Late]] now'),
        ('a-2', BlockType.paragraph, 'Broken [[Bee#Nowhere]] here'),
      ]);
    });
    await _open(tester, a);

    final broken = _controller(tester, 'Broken [[Bee#Nowhere]] here');
    expect(broken.brokenHeadingLinks, {'bee#nowhere'});
    expect(broken.unresolvedLinks, isEmpty);

    await tester.tapAt(_centerOf(tester, 'Go to [[Bee#Late]] now', 'Late'));
    await _waitForEditors(tester, 2);

    expect(find.byType(Editor, skipOffstage: false), findsNWidgets(2));
    expect(_scrolled(tester), greaterThan(0));
    final top = tester.getTopLeft(find.byType(ReorderableListView).last).dy;
    expect(tester.getTopLeft(_field('Late')).dy, closeTo(top, 80));

    await closeApp(tester);
  });

  testWidgets('a missing heading opens the note at its top', (tester) async {
    _size(tester, const Size(800, 900));
    late BlockNode a;
    await tester.runAsync(() async {
      await _note('b', _longNote('b', 'Bee', ['Early', 'Middle', 'Late']));
      a = await _note('a', [
        ('a-t', BlockType.heading1, 'Ant'),
        ('a-1', BlockType.paragraph, 'Broken [[Bee#Nowhere]] here'),
      ]);
    });
    await _open(tester, a);
    await tester.tapAt(
      _centerOf(tester, 'Broken [[Bee#Nowhere]] here', 'Nowhere'),
    );
    await _waitForEditors(tester, 2);
    expect(find.byType(Editor, skipOffstage: false), findsNWidgets(2));
    expect(_scrolled(tester), 0);
    await closeApp(tester);
  });

  testWidgets('focus mode hides the bar and the panels, shows the counts '
      '(FR-3.27)', (tester) async {
    _size(tester, const Size(1300, 800));
    late BlockNode note;
    await tester.runAsync(() async {
      note = await _note('n', [
        ('n-t', BlockType.heading1, 'Plan'),
        ('n-1', BlockType.paragraph, 'one **two** three'),
        ('n-2', BlockType.paragraph, 'four'),
      ]);
    });
    await _open(tester, note);
    expect(find.byType(AppBar), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('focus-mode')));
    await settle(tester);
    expect(find.byType(AppBar), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('focus-stats'))).data,
      '4 words · 17 characters · 1 min read',
    );

    // The selection gets its own counts.
    await tester.tap(_field('one **two** three'));
    await tester.pump();
    _controller(tester, 'one **two** three').selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 11,
    );
    await settle(tester, rounds: 6);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('focus-stats'))).data,
      'Selection: 2 words · 7 characters · 1 min read',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(AppBar), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await settle(tester);
    expect(find.byType(AppBar), findsNothing);
    await tester.tap(find.byKey(const ValueKey('leave-focus-mode')));
    await settle(tester);
    expect(find.byType(AppBar), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('misspelled words are marked and corrected from the menu '
      '(FR-3.25)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      SpellChecker.useForTesting(
        SpellChecker(
          backend: FakeSpellBackend(
            {
              'en': {'plan', 'one', 'word', 'here'},
              'fr': {'mot'},
            },
            suggestions: {
              'en': {
                'wrnog': ['wrong', 'wing'],
              },
            },
          ),
        ),
      );
      // A desktop, where words are corrected with a right click.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      late BlockNode note;
      await tester.runAsync(() async {
        note = await _note('n', [
          ('n-t', BlockType.heading1, 'Plan'),
          ('n-1', BlockType.paragraph, 'one wrnog word mot here'),
        ]);
      });
      await _open(tester, note);
      await settle(tester, rounds: 16);

      final controller = _controller(tester, 'one wrnog word mot here');
      expect(controller.misspelled, [(4, 9, 'wrnog')]);

      // A right click on the word: its corrections, then the dictionary.
      final at = _centerOf(tester, 'one wrnog word mot here', 'wrnog');
      final gesture = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await settle(tester, rounds: 4);
      expect(find.text('wrong'), findsOneWidget);
      expect(find.text('Add to dictionary'), findsOneWidget);
      await tester.tap(find.text('wrong'));
      await settle(tester, rounds: 16);
      expect(controller.text, 'one wrong word mot here');

      // Added to the dictionary, a word is no longer marked.
      controller.text = 'one zorglub word';
      await settle(tester, rounds: 16);
      expect(controller.misspelled.map((m) => m.$3), ['zorglub']);
      await tester.runAsync(
        () => SpellChecker.instance.addToDictionary('zorglub'),
      );
      await settle(tester, rounds: 16);
      expect(controller.misspelled, isEmpty);

      await closeApp(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('resting the pointer on a link previews its section '
      '(FR-5.16)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      _size(tester, const Size(900, 900));
      late BlockNode a;
      await tester.runAsync(() async {
        await _note('b', [
          ('b-t', BlockType.heading1, 'Bee'),
          ('b-1', BlockType.paragraph, 'Start of bee'),
          ('b-h', BlockType.heading2, 'Late'),
          ('b-2', BlockType.paragraph, 'Inside the late part'),
          ('b-h2', BlockType.heading2, 'After'),
          ('b-3', BlockType.paragraph, 'Not in the preview'),
        ]);
        a = await _note('a', [
          ('a-t', BlockType.heading1, 'Ant'),
          ('a-1', BlockType.paragraph, 'Go to [[Bee#Late]] now'),
        ]);
      });
      await _open(tester, a);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(_centerOf(tester, 'Go to [[Bee#Late]] now', 'Bee'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('link-preview')), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester, rounds: 6);
      expect(find.byKey(const ValueKey('link-preview')), findsOneWidget);
      expect(find.text('Inside the late part'), findsOneWidget);
      expect(find.text('Not in the preview'), findsNothing);

      // Away from the link and the card, it goes.
      await gesture.moveTo(const Offset(890, 890));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('link-preview')), findsNothing);

      // Back on it, then "Open".
      await gesture.moveTo(_centerOf(tester, 'Go to [[Bee#Late]] now', 'Late'));
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester, rounds: 6);
      expect(find.byKey(const ValueKey('preview-open')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('preview-open')));
      await _waitForEditors(tester, 2);
      expect(find.byKey(const ValueKey('link-preview')), findsNothing);
      expect(find.byType(Editor, skipOffstage: false), findsNWidgets(2));

      await closeApp(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
