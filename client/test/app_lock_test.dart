import 'dart:convert';

import 'package:Cephal/components/app_lock_gate.dart';
import 'package:Cephal/components/app_lock_settings.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeBiometrics implements Biometrics {
  _FakeBiometrics({this.isAvailable = true});
  bool isAvailable;
  bool pass = true;
  int asked = 0;

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return pass;
  }
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('PBKDF2-HMAC-SHA256 gives the published test vectors', () {
    final password = utf8.encode('password');
    final salt = utf8.encode('salt');
    expect(
      _hex(AppLockService.pbkdf2(password, salt, 1, 32)),
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
    expect(
      _hex(AppLockService.pbkdf2(password, salt, 2, 32)),
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    );
    expect(
      _hex(AppLockService.pbkdf2(password, salt, 4096, 32)),
      'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
    );
  });

  test('codes are 4 to 12 digits', () {
    expect(AppLockService.isValidCode('1234'), isTrue);
    expect(AppLockService.isValidCode('123456789012'), isTrue);
    expect(AppLockService.isValidCode('123'), isFalse);
    expect(AppLockService.isValidCode('1234567890123'), isFalse);
    expect(AppLockService.isValidCode('12a4'), isFalse);
  });

  group('AppLockService', () {
    late MemoryLockStore store;
    late DateTime now;
    late _FakeBiometrics bio;

    AppLockService service() => AppLockService(
      store: store,
      biometrics: bio,
      clock: () => now,
      iterations: 10,
    );

    setUp(() {
      store = MemoryLockStore();
      now = DateTime(2026, 11, 24, 10);
      bio = _FakeBiometrics();
    });

    test('off by default; a set code locks the next start', () async {
      final lock = service();
      await lock.load();
      expect(lock.enabled, isFalse);
      expect(lock.locked, isFalse);

      await lock.setCode('2468');
      expect(lock.enabled, isTrue);
      expect(lock.locked, isFalse);
      // Only a salted hash is kept, never the code.
      expect(store.value, isNot(contains('2468')));

      final next = service();
      await next.load();
      expect(next.locked, isTrue);
      expect(await next.unlock('1111'), UnlockResult.wrong);
      expect(next.locked, isTrue);
      expect(await next.unlock('2468'), UnlockResult.unlocked);
      expect(next.locked, isFalse);
    });

    test('five wrong codes make the user wait, longer each time', () async {
      final lock = service();
      await lock.setCode('2468');
      lock.lock();
      for (var i = 0; i < 4; i++) {
        expect(await lock.unlock('0000'), UnlockResult.wrong);
        expect(lock.waitUntil, isNull);
      }
      expect(await lock.unlock('0000'), UnlockResult.wrong);
      expect(lock.waitUntil, now.add(AppLockService.firstWait));
      // Even the right code waits.
      expect(await lock.unlock('2468'), UnlockResult.waiting);

      // The wait survives a restart.
      final restarted = service();
      await restarted.load();
      expect(restarted.waitUntil, now.add(AppLockService.firstWait));

      now = now.add(const Duration(seconds: 31));
      expect(await lock.unlock('0000'), UnlockResult.wrong);
      expect(lock.waitUntil, now.add(const Duration(seconds: 60)));

      now = now.add(const Duration(seconds: 61));
      expect(await lock.unlock('2468'), UnlockResult.unlocked);
      // A right code starts the count again.
      lock.lock();
      expect(await lock.unlock('0000'), UnlockResult.wrong);
      expect(lock.waitUntil, isNull);
    });

    test('locks again after the chosen time away', () async {
      final lock = service();
      await lock.setCode('2468');

      // Immediately: going to the background locks.
      lock.onBackground();
      expect(lock.locked, isTrue);
      await lock.unlock('2468');

      await lock.setDelay(LockDelay.oneMinute);
      lock.onBackground();
      expect(lock.locked, isFalse);
      now = now.add(const Duration(seconds: 59));
      lock.onForeground();
      expect(lock.locked, isFalse);

      lock.onBackground();
      now = now.add(const Duration(minutes: 1));
      lock.onForeground();
      expect(lock.locked, isTrue);
    });

    test('a recording keeps the app unlocked until it ends (FR-9.7)', () async {
      final lock = service();
      await lock.setCode('2468');

      // Immediately: no lock while held, a lock once released away.
      final release = lock.keepUnlocked();
      expect(lock.keptUnlocked, isTrue);
      lock.onBackground();
      now = now.add(const Duration(minutes: 10));
      lock.onForeground();
      expect(lock.locked, isFalse);
      lock.onBackground();
      expect(lock.locked, isFalse);
      release();
      expect(lock.keptUnlocked, isFalse);
      expect(lock.locked, isTrue);
      lock.onForeground();
      await lock.unlock('2468');

      // With a delay, it counts from the end of the recording.
      await lock.setDelay(LockDelay.oneMinute);
      final again = lock.keepUnlocked();
      lock.onBackground();
      now = now.add(const Duration(minutes: 5));
      again();
      again(); // A second call changes nothing.
      now = now.add(const Duration(seconds: 59));
      lock.onForeground();
      expect(lock.locked, isFalse);

      // Released in the foreground: nothing locks.
      final third = lock.keepUnlocked();
      third();
      expect(lock.locked, isFalse);
    });

    test('biometrics unlock only when turned on and available', () async {
      final lock = service();
      await lock.load();
      await lock.setCode('2468');
      lock.lock();
      expect(await lock.unlockWithBiometrics('why'), isFalse);
      expect(bio.asked, 0);

      await lock.setBiometrics(true);
      bio.pass = false;
      expect(await lock.unlockWithBiometrics('why'), isFalse);
      expect(lock.locked, isTrue);
      bio.pass = true;
      expect(await lock.unlockWithBiometrics('why'), isTrue);
      expect(lock.locked, isFalse);

      bio.isAvailable = false;
      final other = service();
      await other.load();
      expect(other.canUseBiometrics, isFalse);
    });

    test('disable and a restored backup take the lock away', () async {
      final lock = service();
      await lock.setCode('2468');
      lock.lock();
      var reloaded = 0;
      lock.onDataReplaced = () => reloaded++;
      await lock.dataReplaced();
      expect(lock.enabled, isFalse);
      expect(lock.locked, isFalse);
      expect(store.value, isNull);
      expect(reloaded, 1);
    });
  });

  group('widgets', () {
    Widget app(AppLockService lock, Widget home) =>
        ChangeNotifierProvider.value(
          value: lock,
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => AppLockGate(child: child!),
            home: home,
          ),
        );

    testWidgets('the lock screen covers the app until the code is right', (
      tester,
    ) async {
      final lock = AppLockService(
        store: MemoryLockStore(),
        biometrics: _FakeBiometrics(isAvailable: false),
        iterations: 10,
      );
      await tester.runAsync(() async {
        await lock.setCode('2468');
        lock.lock();
      });
      var tapped = 0;
      await tester.pumpWidget(
        app(
          lock,
          Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('behind'),
                onPressed: () => tapped++,
                child: const Text('secret note'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('lock-screen')), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('behind')),
        warnIfMissed: false,
      );
      expect(tapped, 0);

      await tester.enterText(find.byKey(const ValueKey('lock-code')), '1111');
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('lock-unlock'))),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.text('Wrong code'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('lock-code')), '2468');
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('lock-unlock'))),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('lock-screen')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('behind')));
      expect(tapped, 1);
    });

    testWidgets('the forgotten code dialog offers a restore', (tester) async {
      final lock = AppLockService(
        store: MemoryLockStore(),
        biometrics: _FakeBiometrics(isAvailable: false),
        iterations: 10,
      );
      await tester.runAsync(() async {
        await lock.setCode('2468');
        lock.lock();
      });
      await tester.pumpWidget(app(lock, const Scaffold()));
      await tester.tap(find.byKey(const ValueKey('lock-forgot')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lock-restore')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lock.locked, isTrue);
    });

    testWidgets('settings turn the lock on with a code typed twice', (
      tester,
    ) async {
      final lock = AppLockService(
        store: MemoryLockStore(),
        biometrics: _FakeBiometrics(isAvailable: false),
        iterations: 10,
      );
      await tester.runAsync(lock.load);
      await tester.pumpWidget(app(lock, const AppLockSettingsPage()));
      await tester.tap(find.byKey(const ValueKey('lock-switch')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('new-code')), '12');
      await tester.tap(find.byKey(const ValueKey('new-code-save')));
      await tester.pump();
      expect(find.text('Use 4 to 12 digits'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('new-code')), '2468');
      await tester.enterText(
        find.byKey(const ValueKey('new-code-again')),
        '2469',
      );
      await tester.tap(find.byKey(const ValueKey('new-code-save')));
      await tester.pump();
      expect(find.text('The two codes differ'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('new-code-again')),
        '2468',
      );
      await tester.tap(find.byKey(const ValueKey('new-code-save')));
      for (var i = 0; i < 5 && !lock.enabled; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      await tester.pumpAndSettle();
      expect(lock.enabled, isTrue);
      expect(lock.locked, isFalse);
      expect(find.byKey(const ValueKey('lock-change-code')), findsOneWidget);
      expect(find.text('No biometrics on this device'), findsOneWidget);
    });
  });
}
