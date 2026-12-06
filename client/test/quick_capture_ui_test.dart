import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _fab({required Map<String, int> taps}) {
  void count(String what) => taps.update(what, (n) => n + 1, ifAbsent: () => 1);
  return MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      floatingActionButton: CephalFab(
        isVisible: true,
        onAddNote: () => count('note'),
        onQuickNote: () => count('quick'),
        onVoiceNote: () => count('voice'),
      ),
    ),
  );
}

void main() {
  group('add button', () {
    final both = TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    });

    testWidgets('a tap is a note in the folder, at once', (tester) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));

      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();

      expect(taps, {'note': 1});
    }, variant: both);

    testWidgets('a long press or a right click is a quick note', (
      tester,
    ) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));

      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1});

      await tester.tap(
        find.byKey(const ValueKey('fab-add')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(taps, {'quick': 2});
    }, variant: both);

    testWidgets('the microphone records a voice note in one tap', (
      tester,
    ) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));

      await tester.tap(find.byKey(const ValueKey('fab-voice')));
      await tester.pumpAndSettle();

      expect(taps, {'voice': 1});
    }, variant: both);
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
