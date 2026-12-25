@Tags(['benchmark'])
library;

import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/support.dart';

/// What a key typed and a move of the caret cost in a note of many blocks
/// (FR-15.1): the editor's own work, then the frame. Report in
/// `docs/benchmarks/saves.md`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  for (final count in [20, 1000, 3000]) {
    testWidgets('typing in a note of $count blocks', (tester) async {
      final db = (await tester.runAsync(openTestDatabase))!;
      BlockDatabase.useDatabaseForTesting(db);
      final note = blockNode('n', BlockType.note, 'Long', 0);
      note.children!.add(
        blockNode('t', BlockType.heading1, 'Long', 0, parentId: 'n'),
      );
      for (var i = 1; i < count; i++) {
        note.children!.add(
          blockNode(
            'b$i',
            switch (i % 20) {
              3 => BlockType.heading2,
              7 || 8 || 9 => BlockType.todoItem,
              _ => BlockType.paragraph,
            },
            'Block $i holds a few words, as a line of a note does.',
            i.toDouble(),
            parentId: 'n',
          ),
        );
      }
      final outline = NoteOutline();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: RichTextEditor(node: note, outline: outline)),
        ),
      );
      await settle(tester);
      final editor = tester.state<RichTextEditorState>(
        find.byType(RichTextEditor),
      );
      final block = editor.editorBlocks[1];
      block.focusNode.requestFocus();
      await settle(tester);

      Future<(int, int)> measure(void Function(int i) change) async {
        final work = <int>[], frame = <int>[];
        for (var i = 0; i < 60; i++) {
          final watch = Stopwatch()..start();
          change(i);
          // The microtasks the change left.
          await null;
          await null;
          work.add(watch.elapsedMicroseconds);
          watch.reset();
          await tester.pump(const Duration(milliseconds: 30));
          frame.add(watch.elapsedMicroseconds);
        }
        work.sort();
        frame.sort();
        return (work[30], frame[30]);
      }

      final typed = await measure((_) {
        final text = '${block.text}a';
        block.controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      });
      final moved = await measure((i) {
        block.selection = TextSelection.collapsed(offset: i % 20);
      });
      // Enter at the end of a block: a new one under it, which takes the
      // caret.
      final before = editor.editorBlocks.length;
      final enters = <(int, int)>[];
      for (var i = 1; i <= 30; i++) {
        final at = editor.editorBlocks[i];
        at.focusNode.requestFocus();
        at.selection = TextSelection.collapsed(offset: at.text.length);
        await settle(tester, rounds: 3);
        final text = '${at.text}\n';
        final watch = Stopwatch()..start();
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
        await null;
        await null;
        final work = watch.elapsedMicroseconds;
        watch.reset();
        await tester.pump(const Duration(milliseconds: 30));
        enters.add((work, watch.elapsedMicroseconds));
      }
      final added = editor.editorBlocks.length - before;
      enters.sort((a, b) => (a.$1 + a.$2).compareTo(b.$1 + b.$2));
      final entered = enters[enters.length ~/ 2];
      final watch = Stopwatch()..start();
      await tester.runAsync(editor.refreshLinkStatus);
      final links = watch.elapsedMicroseconds;
      // ignore: avoid_print
      print(
        'BENCH $count blocks: key ${typed.$1} us + frame ${typed.$2} us, '
        'caret ${moved.$1} us + frame ${moved.$2} us, '
        'Enter ${entered.$1} us + frame ${entered.$2} us ($added added), '
        'links after a pause $links us',
      );
      await closeApp(tester);
      BlockDatabase.useDatabaseForTesting(null);
      await tester.runAsync(db.close);
    });
  }
}
