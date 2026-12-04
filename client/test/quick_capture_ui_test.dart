import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/expendable_fab.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _fab({required Map<String, int> taps}) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  home: Scaffold(
    body: SizedBox(
      width: 400,
      height: 600,
      child: CephalFab(
        isVisible: true,
        onAddNote: () => taps.update('note', (n) => n + 1, ifAbsent: () => 1),
        onQuickNote:
            () => taps.update('quick', (n) => n + 1, ifAbsent: () => 1),
        onVoiceNote: () {},
        onFromTemplate: () {},
        onPickImage: () {},
        onPickPdf: () {},
        onPickFile: () {},
      ),
    ),
  ),
);

void main() {
  group('expandable FAB', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('on a phone a tap is a quick note, a long press unfolds', (
      tester,
    ) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));
      final fab = tester.state<CephalExpandableFabState>(
        find.byType(CephalExpandableFab),
      );

      await tester.tap(find.byIcon(Icons.create));
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1});
      expect(fab.isOpen, isFalse);

      await tester.longPress(find.byIcon(Icons.create));
      await tester.pumpAndSettle();
      expect(fab.isOpen, isTrue);
      await tester.tap(find.byTooltip('New note'));
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1, 'note': 1});
      expect(fab.isOpen, isFalse);
    });

    testWidgets('folds back after an action is chosen', (tester) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));
      final fab = tester.state<CephalExpandableFabState>(
        find.byType(CephalExpandableFab),
      );

      await tester.tap(find.byIcon(Icons.create));
      await tester.pumpAndSettle();
      expect(fab.isOpen, isTrue);

      await tester.tap(find.byTooltip('Quick note (Inbox)'));
      await tester.pumpAndSettle();

      expect(taps['quick'], 1);
      expect(fab.isOpen, isFalse);
    }, variant: desktop);

    testWidgets('every action folds it back, not only the first', (
      tester,
    ) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));
      final fab = tester.state<CephalExpandableFabState>(
        find.byType(CephalExpandableFab),
      );

      for (final tooltip in ['New note', 'Quick note (Inbox)']) {
        await tester.tap(find.byIcon(Icons.create));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        expect(fab.isOpen, isFalse, reason: tooltip);
      }
      expect(taps, {'note': 1, 'quick': 1});
    }, variant: desktop);
  });

  group('QuickNoteShortcut', () {
    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey modifier,
      LogicalKeyboardKey key,
    ) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.sendKeyUpEvent(modifier);
    }

    testWidgets('Ctrl+N and Cmd+N trigger it even with nothing focused', (
      tester,
    ) async {
      var count = 0;
      final shortcut = QuickNoteShortcut(() => count++)..attach();
      addTearDown(shortcut.detach);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(),
        ),
      );

      await press(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyN,
      );
      await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.keyN);

      expect(count, 2);
    });

    testWidgets('does not fire on N alone, other keys or extra modifiers', (
      tester,
    ) async {
      var count = 0;
      final shortcut = QuickNoteShortcut(() => count++)..attach();
      addTearDown(shortcut.detach);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await press(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyM,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyN,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      expect(count, 0);
    });

    testWidgets('stops firing once detached', (tester) async {
      var count = 0;
      final shortcut = QuickNoteShortcut(() => count++)..attach();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(),
        ),
      );

      shortcut.detach();
      await press(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyN,
      );

      expect(count, 0);
    });
  });
}
