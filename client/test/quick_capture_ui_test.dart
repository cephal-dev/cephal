import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/photo_capture.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
        onAction: (action) => count(action.name),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AddButtonSettings.instance.reset();
  });
  tearDown(() {
    PhotoCapture.availableForTesting = null;
    AddButtonSettings.instance.reset();
  });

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

    testWidgets('as installed, a long press or a right click opens the list, '
        'which makes folders', (tester) async {
      final taps = <String, int>{};
      await tester.pumpWidget(_fab(taps: taps));

      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      expect(taps, isEmpty);
      await tester.tap(find.text('Create folder'));
      await tester.pumpAndSettle();
      expect(taps, {'folder': 1});

      await tester.tap(
        find.byKey(const ValueKey('fab-add')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Note in the Inbox'));
      await tester.pumpAndSettle();
      expect(taps, {'folder': 1, 'quick': 1});
    }, variant: both);

    testWidgets('a long press is a quick note at once when chosen', (
      tester,
    ) async {
      final taps = <String, int>{};
      await AddButtonSettings.instance.setLongPress(AddButtonLongPress.inbox);
      await tester.pumpWidget(_fab(taps: taps));
      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1});
    });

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

  group('add button, as chosen in the settings', () {
    final settings = AddButtonSettings.instance;
    final add = find.byKey(const ValueKey('fab-add'));

    testWidgets('each gesture makes the note chosen', (tester) async {
      final taps = <String, int>{};
      await settings.setTap(AddButtonTap.inbox);
      await settings.setLongPress(AddButtonLongPress.folder);
      await tester.pumpWidget(_fab(taps: taps));

      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1});

      await tester.longPress(add);
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1, 'note': 1});

      // The same note for both, if that is what the user wants.
      await settings.setTap(AddButtonTap.folder);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(taps, {'quick': 1, 'note': 2});
    });

    testWidgets('the microphone is left out', (tester) async {
      await tester.pumpWidget(_fab(taps: {}));
      expect(find.byKey(const ValueKey('fab-voice')), findsOneWidget);
      await settings.setMicrophone(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fab-voice')), findsNothing);
    });

    testWidgets('a long press opens the list of actions', (tester) async {
      PhotoCapture.availableForTesting = true;
      final taps = <String, int>{};
      await settings.setLongPress(AddButtonLongPress.actions);
      await tester.pumpWidget(_fab(taps: taps));

      for (final (label, what) in [
        ('Note in the folder shown', 'note'),
        ('Note in the Inbox', 'quick'),
        ('Create folder', 'folder'),
        ('Voice note', 'voiceNote'),
        ('Take a photo', 'photo'),
        ('Choose a photo', 'choosePhoto'),
        ('Choose a file', 'file'),
        ('Note from a template', 'template'),
      ]) {
        taps.clear();
        await tester.longPress(add);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(taps, {what: 1});
        expect(find.text(label), findsNothing, reason: 'the list is closed');
      }
    });

    testWidgets('the list closes with its button or a tap beside it, and '
        'does nothing', (tester) async {
      final taps = <String, int>{};
      await settings.setLongPress(AddButtonLongPress.actions);
      await tester.pumpWidget(_fab(taps: taps));

      await tester.longPress(add);
      await tester.pumpAndSettle();
      final close = find.byKey(const ValueKey('fab-close'));
      expect(
        tester.getRect(close),
        tester.getRect(add),
        reason: 'it takes the place of the add button',
      );
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(close, findsNothing);

      await tester.longPress(add);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(close, findsNothing);
      expect(taps, isEmpty);
    });

    testWidgets('the list scrolls on a phone held sideways, in large text', (
      tester,
    ) async {
      PhotoCapture.availableForTesting = true;
      tester.view.physicalSize = const Size(640, 320);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final taps = <String, int>{};
      await settings.setLongPress(AddButtonLongPress.actions);
      await tester.pumpWidget(_fab(taps: taps));

      await tester.longPress(add);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(SingleChildScrollView)).dy,
        greaterThanOrEqualTo(0),
        reason: 'the list stays on the screen',
      );
      final template = find.text('Note from a template');
      await tester.ensureVisible(template);
      await tester.pumpAndSettle();
      await tester.tap(template);
      await tester.pumpAndSettle();
      expect(taps, {'template': 1});
    });

    test('the settings are kept, and the list never empties', () async {
      PhotoCapture.availableForTesting = false;
      await settings.setTap(AddButtonTap.inbox);
      await settings.setLongPress(AddButtonLongPress.actions);
      await settings.setMicrophone(false);
      expect(settings.actions, isNot(contains(AddButtonAction.photo)));
      expect(settings.actions, isNot(contains(AddButtonAction.choosePhoto)));
      for (final action in AddButtonAction.values) {
        await settings.setAction(action, shown: false);
      }
      expect(settings.actions, [AddButtonAction.folderNote]);
      expect(settings.makesFolders, isFalse);
      await settings.setAction(AddButtonAction.file, shown: true);

      settings.reset();
      await settings.load();
      expect(settings.tap, AddButtonTap.inbox);
      expect(settings.longPress, AddButtonLongPress.actions);
      expect(settings.microphone, isFalse);
      expect(settings.actions, [
        AddButtonAction.file,
        AddButtonAction.folderNote,
      ]);
    });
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
