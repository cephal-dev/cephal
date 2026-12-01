import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/backup_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

late Directory tmp;
late DateTime now;
late List<String> created;

/// A backup that just writes its path: the content is not under test here.
Future<BackupSummary> _fakeBackup(String path) async {
  created.add(path);
  await File(path).writeAsString('backup of $now');
  return const BackupSummary(attachments: 0, bytes: 1);
}

AutoBackupService _service({
  Future<BackupSummary> Function(String)? create,
  String? folder,
}) => AutoBackupService(
  create: create ?? _fakeBackup,
  defaultFolder: folder ?? p.join(tmp.path, 'backups'),
  clock: () => now,
);

List<String> _files([String? folder]) {
  final dir = Directory(folder ?? p.join(tmp.path, 'backups'));
  if (!dir.existsSync()) return [];
  return [for (final f in dir.listSync()) p.basename(f.path)]..sort();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_auto_backup_');
    now = DateTime(2026, 11, 23, 10, 30);
    created = [];
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  group('when it is due', () {
    test('on by default, keeping 7, and due when none was ever made', () async {
      final s = _service();
      await s.load();

      expect(s.enabled, isTrue);
      expect(s.keep, 7);
      expect(s.lastSuccess, isNull);
      expect(s.isDue(), isTrue);
    });

    test('not twice in a day, again the next day', () async {
      final s = _service();
      await s.load();
      expect(await s.runIfDue(), isTrue);

      now = DateTime(2026, 11, 23, 23, 59);
      expect(s.isDue(), isFalse);
      expect(await s.runIfDue(), isFalse);
      expect(created, hasLength(1));

      now = DateTime(2026, 11, 24, 0, 1);
      expect(s.isDue(), isTrue);
      expect(await s.runIfDue(), isTrue);
      expect(_files(), [
        'cephal-backup-2026-11-23.zip',
        'cephal-backup-2026-11-24.zip',
      ]);
    });

    test(
      'a day missed with the app closed is made up at the next opening',
      () async {
        final s = _service();
        await s.load();
        await s.runIfDue();

        now = DateTime(2026, 11, 27, 8);
        expect(await s.runIfDue(), isTrue);

        expect(_files(), [
          'cephal-backup-2026-11-23.zip',
          'cephal-backup-2026-11-27.zip',
        ]);
      },
    );

    test('switched off, nothing is made', () async {
      final s = _service();
      await s.load();
      await s.setEnabled(false);

      expect(s.isDue(), isFalse);
      expect(await s.runIfDue(), isFalse);
      expect(created, isEmpty);
    });

    test('run now makes one even if one exists today', () async {
      final s = _service();
      await s.load();
      await s.runNow();
      expect(await s.runNow(), isTrue);

      expect(created, hasLength(2));
      expect(_files(), ['cephal-backup-2026-11-23.zip']);
    });
  });

  group('writing', () {
    test('goes to a partial file that is renamed once complete', () async {
      String? seen;
      final s = _service(
        create: (path) async {
          seen = path;
          await File(path).writeAsString('x');
          // While it is being written, there is no backup yet.
          expect(_files(), ['cephal-backup-2026-11-23.zip.partial']);
          return const BackupSummary(attachments: 0, bytes: 1);
        },
      );
      await s.load();
      await s.runNow();

      expect(seen, endsWith('.zip.partial'));
      expect(_files(), ['cephal-backup-2026-11-23.zip']);
    });

    test('creates the folder, even a deep one', () async {
      final folder = p.join(tmp.path, 'a', 'b', 'c');
      final s = _service(folder: folder);
      await s.load();
      await s.runNow();

      expect(_files(folder), ['cephal-backup-2026-11-23.zip']);
    });

    test('remembers the day it succeeded', () async {
      final s = _service();
      await s.load();
      await s.runNow();

      expect(s.lastSuccess, now);
      final again = _service();
      await again.load();
      expect(again.lastSuccess, now);
      expect(again.isDue(), isFalse);
    });
  });

  group('keeping the latest', () {
    Future<void> daily(AutoBackupService s, int days) async {
      for (var d = 1; d <= days; d++) {
        now = DateTime(2026, 11, d, 9);
        await s.runIfDue();
      }
    }

    test('7 by default, the oldest go', () async {
      final s = _service();
      await s.load();
      await daily(s, 10);

      expect(_files(), [
        for (var d = 4; d <= 10; d++)
          'cephal-backup-2026-11-${d.toString().padLeft(2, '0')}.zip',
      ]);
    });

    test('the number can be changed, and applies to the next run', () async {
      final s = _service();
      await s.load();
      await daily(s, 6);
      await s.setKeep(3);
      now = DateTime(2026, 11, 7, 9);
      await s.runIfDue();

      expect(_files(), [
        'cephal-backup-2026-11-05.zip',
        'cephal-backup-2026-11-06.zip',
        'cephal-backup-2026-11-07.zip',
      ]);
    });

    test('files that are not ours are never touched', () async {
      final folder = p.join(tmp.path, 'backups');
      await Directory(folder).create(recursive: true);
      for (final name in [
        'notes.txt',
        'cephal-backup-final.zip',
        'photo.zip',
      ]) {
        await File(p.join(folder, name)).writeAsString('mine');
      }
      final s = _service();
      await s.load();
      await s.setKeep(1);
      await daily(s, 3);

      expect(_files(), [
        'cephal-backup-2026-11-03.zip',
        'cephal-backup-final.zip',
        'notes.txt',
        'photo.zip',
      ]);
    });

    test('never fewer than one is kept', () async {
      final s = _service();
      await s.load();
      await s.setKeep(0);
      expect(s.keep, 1);
    });
  });

  group('failures', () {
    test('the last good backup survives a failed one', () async {
      final s = _service();
      await s.load();
      await s.setKeep(1);
      await s.runNow();
      expect(_files(), ['cephal-backup-2026-11-23.zip']);

      now = DateTime(2026, 11, 24, 9);
      final failing = _service(
        create: (path) async {
          await File(path).writeAsString('half');
          throw const FileSystemException('No space left on device');
        },
      );
      await failing.load();
      expect(await failing.runIfDue(), isFalse);

      // The old one is still there (it was not pruned), nothing partial is left.
      expect(_files(), ['cephal-backup-2026-11-23.zip']);
      expect(failing.lastError, contains('No space left'));
      expect(failing.lastSuccess, DateTime(2026, 11, 23, 10, 30));
      expect(failing.isDue(), isTrue);
    });

    test('a failure is remembered, and a success clears it', () async {
      var fail = true;
      final s = _service(
        create: (path) async {
          if (fail) throw StateError('disk gone');
          return _fakeBackup(path);
        },
      );
      await s.load();
      await s.runNow();
      expect(s.lastError, contains('disk gone'));

      final reopened = _service();
      await reopened.load();
      expect(reopened.lastError, contains('disk gone'));

      fail = false;
      expect(await s.runNow(), isTrue);
      expect(s.lastError, isNull);
    });

    test('the notice can be dismissed', () async {
      final s = _service(create: (_) async => throw StateError('nope'));
      await s.load();
      await s.runNow();
      expect(s.lastError, isNotNull);

      await s.dismissError();
      expect(s.lastError, isNull);
      final reopened = _service();
      await reopened.load();
      expect(reopened.lastError, isNull);
    });

    test('a folder that cannot be created is a failure, not a crash', () async {
      final blocker = File(p.join(tmp.path, 'file'))..writeAsStringSync('x');
      final s = _service(folder: p.join(blocker.path, 'inside'));
      await s.load();

      expect(await s.runNow(), isFalse);
      expect(s.lastError, isNotNull);
    });

    test('debris of an interrupted run is cleaned up', () async {
      final folder = p.join(tmp.path, 'backups');
      await Directory(folder).create(recursive: true);
      await File(
        p.join(folder, 'cephal-backup-2026-11-20.zip.partial'),
      ).writeAsString('half');
      final s = _service();
      await s.load();
      await s.runNow();

      expect(_files(), ['cephal-backup-2026-11-23.zip']);
    });

    test('a second run while one is going on does not double it', () async {
      final gate = Completer<void>();
      final s = _service(
        create: (path) async {
          await gate.future;
          return _fakeBackup(path);
        },
      );
      await s.load();

      final first = s.runNow();
      expect(s.running, isTrue);
      expect(await s.runNow(), isFalse);
      gate.complete();

      expect(await first, isTrue);
      expect(created, hasLength(1));
    });
  });

  group('settings', () {
    test('are kept between launches', () async {
      final s = _service();
      await s.load();
      await s.setEnabled(false);
      await s.setKeep(14);
      expect(await s.setFolder(p.join(tmp.path, 'elsewhere')), isTrue);

      final again = _service();
      await again.load();
      expect(again.enabled, isFalse);
      expect(again.keep, 14);
      expect(again.folder, p.join(tmp.path, 'elsewhere'));
      expect(again.effectiveFolder, p.join(tmp.path, 'elsewhere'));
    });

    test('a folder where nothing can be written is refused', () async {
      final blocker = File(p.join(tmp.path, 'file'))..writeAsStringSync('x');
      final s = _service();
      await s.load();

      expect(await s.setFolder(p.join(blocker.path, 'inside')), isFalse);
      expect(s.folder, isNull);
      expect(s.effectiveFolder, p.join(tmp.path, 'backups'));
    });

    test('the default folder can be brought back', () async {
      final s = _service();
      await s.load();
      await s.setFolder(p.join(tmp.path, 'elsewhere'));
      await s.setFolder(null);

      expect(s.folder, isNull);
      final again = _service();
      await again.load();
      expect(again.folder, isNull);
    });

    test('the backup goes to the chosen folder', () async {
      final folder = p.join(tmp.path, 'elsewhere');
      final s = _service();
      await s.load();
      await s.setFolder(folder);
      await s.runNow();

      expect(_files(folder), ['cephal-backup-2026-11-23.zip']);
      expect(_files(), isEmpty);
    });
  });

  group('the settings dialog and the notice', () {
    Widget app(AutoBackupService s, Widget child) =>
        ChangeNotifierProvider<AutoBackupService>.value(
          value: s,
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: child),
          ),
        );

    Future<void> openDialog(WidgetTester tester, AutoBackupService s) async {
      await tester.pumpWidget(
        app(
          s,
          Builder(
            builder:
                (context) => TextButton(
                  onPressed: () => AutoBackupSettings.show(context),
                  child: const Text('open'),
                ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('show the state, switch it off and back up now', (
      tester,
    ) async {
      final s = _service();
      await tester.runAsync(s.load);
      await openDialog(tester, s);

      expect(find.text('No backup made yet'), findsOneWidget);
      expect(find.text('App storage (the default)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('auto-backup-switch')));
      await tester.pump();
      expect(s.enabled, isFalse);

      await tester.ensureVisible(find.byKey(const ValueKey('auto-backup-now')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('auto-backup-now')));
      // Real file I/O: let it finish, then paint, a few times over.
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(s.lastSuccess, now);
      expect(find.textContaining('Last backup:'), findsOneWidget);
      expect(find.text('No backup made yet'), findsNothing);
    });

    testWidgets('the number to keep can be picked', (tester) async {
      final s = _service();
      await tester.runAsync(s.load);
      await openDialog(tester, s);

      await tester.tap(find.byKey(const ValueKey('auto-backup-keep')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('30 backups').last);
      await tester.pump(const Duration(milliseconds: 400));

      expect(s.keep, 30);
    });

    testWidgets('the notice appears on a failure and can be dismissed', (
      tester,
    ) async {
      final s = _service(create: (_) async => throw StateError('disk full'));
      await tester.runAsync(s.load);
      await tester.pumpWidget(app(s, const AutoBackupBanner()));
      expect(find.byKey(const ValueKey('auto-backup-banner')), findsNothing);

      await tester.runAsync(s.runNow);
      await tester.pump();
      expect(find.byKey(const ValueKey('auto-backup-banner')), findsOneWidget);
      expect(find.textContaining('disk full'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('auto-backup-banner')), findsNothing);
    });
  });
}
