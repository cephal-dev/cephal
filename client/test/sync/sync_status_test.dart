import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/components/sync_status.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/app_localizations_en.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/device_name.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_errors.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// The sync status of the home screen and the names of the devices
/// (FR-12.7, sync design step 8).
void main() {
  sqfliteFfiInit();
  final l10n = AppLocalizationsEn();
  final now = DateTime(2026, 11, 30, 12);

  SyncPeer peer(
    String id, {
    String? name,
    DateTime? lastSync,
    String? lastError,
  }) => SyncPeer(
    id: id,
    name: name ?? id,
    publicKey: Uint8List(32),
    lastSync: lastSync,
    lastError: lastError,
  );

  SyncService service() => SyncService(
    database: () => throw UnimplementedError(),
    keys: MemoryKeyStore(),
    discovery: LocalDiscovery(LocalNetwork()),
    recoveredTitle: () => 'Recovered',
    deviceName: () => 'computer',
  );

  test('the status follows the paired devices and their sessions', () {
    final s = service();
    expect(s.status.state, SyncState.off);

    s.peers = [
      peer('phone', lastSync: now.subtract(const Duration(minutes: 5))),
      peer('tablet', lastSync: now.subtract(const Duration(hours: 2))),
    ];
    expect(s.status.state, SyncState.idle);
    expect(s.status.lastSync, now.subtract(const Duration(minutes: 5)));

    s.syncing.add('phone');
    expect(s.status.state, SyncState.syncing);
    s.syncing.clear();

    s.peers = [
      peer('phone', name: 'Phone', lastError: 'timeout'),
      peer('tablet', lastSync: now),
    ];
    expect(s.status.state, SyncState.error);
    expect(s.status.failing, ['Phone']);

    s.peers = [peer('tablet', lastSync: now)];
    s.error = 'no network';
    expect(s.status.state, SyncState.error);
    expect(s.status.failing, isEmpty);
  });

  test('an error is read as a kind, and an unreachable device is no failure '
      '(#189)', () {
    expect(
      SyncErrorKind.of(
        'ChannelException: cannot reach the device: SocketException: '
        'Connection refused (OS Error: Connection refused, errno = 61)',
      ),
      SyncErrorKind.unreachable,
    );
    expect(SyncErrorKind.of('ChannelException: no address'),
        SyncErrorKind.unreachable);
    expect(SyncErrorKind.of('ChannelException: timeout'), SyncErrorKind.timeout);
    expect(SyncErrorKind.of('ChannelException: unknown device'),
        SyncErrorKind.unpaired);
    expect(SyncErrorKind.of('ChannelException: protocol version 3'),
        SyncErrorKind.otherVersion);
    expect(SyncErrorKind.of('ChannelException: connection closed'),
        SyncErrorKind.interrupted);
    expect(SyncErrorKind.of('Bad state: something'), SyncErrorKind.other);

    final s = service()
      ..peers = [
        peer(
          'phone',
          name: 'Phone',
          lastError: 'ChannelException: cannot reach the device: x',
          lastSync: now,
        ),
      ];
    expect(s.status.state, SyncState.idle);
  });

  testWidgets('an error reads as a sentence, its detail one tap away (#189)', (
    tester,
  ) async {
    const raw =
        'ChannelException: cannot reach the device: SocketException: '
        'Connection refused (OS Error: Connection refused, errno = 61), '
        'address = 192.168.1.20, port = 53120';
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('fr'),
        home: Scaffold(body: SyncErrorLine(error: raw, peerName: 'PC')),
      ),
    );
    expect(find.textContaining('Ne répond pas'), findsOneWidget);
    expect(find.textContaining('ChannelException'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sync-error')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-error-text')), findsOneWidget);
    expect(find.text(raw), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text(raw), findsNothing);
  });

  test('the last sync reads as a time ago', () async {
    await initializeDateFormatting('en');
    String since(Duration? ago) => SyncStatusView.since(
      ago == null ? null : now.subtract(ago),
      l10n,
      'en',
      now: now,
    );
    expect(since(null), 'Not synced yet');
    expect(since(const Duration(seconds: 20)), 'Synced just now');
    expect(since(const Duration(minutes: 7)), 'Synced 7 min ago');
    expect(since(const Duration(hours: 3)), 'Synced 3 h ago');
    expect(since(const Duration(days: 3)), 'Synced on Nov 27, 2026');

    final s = service()..peers = [peer('phone', name: 'Phone', lastError: 'x')];
    final view = SyncStatusView.of(s, l10n, 'en', now: now);
    expect(view.isError, isTrue);
    expect(view.icon, Icons.sync_problem);
    expect(view.detail, 'Sync failed with Phone');
  });

  test('the device name is the computer\'s until the user gives one', () async {
    SharedPreferences.setMockInitialValues({});
    final names = DeviceName.instance;
    await names.load();
    await names.set(null);
    expect(names.value, DeviceIdentity.defaultName);
    expect(names.isCustom, isFalse);

    await names.set('  Desk  ');
    expect(names.value, 'Desk');
    await names.load();
    expect(names.value, 'Desk');

    await names.set('x' * 60);
    expect(names.value.length, DeviceName.maxLength);

    await names.set('   ');
    expect(names.isCustom, isFalse);
    expect(names.value, DeviceIdentity.defaultName);
  });

  testWidgets('the bar shows the status only once a device is paired', (
    tester,
  ) async {
    final s = service();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(appBar: AppBar(actions: [SyncStatusButton(service: s)])),
      ),
    );
    expect(find.byKey(const ValueKey('sync-status')), findsNothing);

    s.peers = [peer('phone', lastSync: DateTime.now())];
    s.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('sync-status')), findsOneWidget);
    expect(find.byTooltip('Synced just now'), findsOneWidget);

    s.peers = [peer('phone', name: 'Phone', lastError: 'refused')];
    s.notifyListeners();
    await tester.pump();
    expect(find.byIcon(Icons.sync_problem), findsOneWidget);
    expect(find.byTooltip('Sync failed with Phone'), findsOneWidget);
  });

  testWidgets('a paired device and this one are renamed from the page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await DeviceName.instance.load();
    late Directory tmp;
    late Replica a;
    late SyncService s;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('cephal_sync_status_');
      a = await Replica.open(tmp, 'a');
      await SyncPeers(a.db).add('phone-id', 'phone', Uint8List(32));
      s = SyncService(
        database: () async => a.db,
        keys: MemoryKeyStore(),
        discovery: LocalDiscovery(LocalNetwork()),
        recoveredTitle: () => 'Recovered',
        deviceName: () => DeviceName.instance.value,
        portPool: const [],
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SyncDevicesPage(service: s),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Waits (at most about 6 s) until [done].
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 20 && !done(); i++) {
        await settle();
      }
    }

    await until(
      () =>
          find
              .byKey(const ValueKey('sync-peer-phone-id'))
              .evaluate()
              .isNotEmpty,
    );
    expect(find.byKey(const ValueKey('sync-peer-phone-id')), findsOneWidget);

    // A paired device: only the name shown here changes.
    await tester.tap(find.byKey(const ValueKey('sync-rename-phone-id')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('sync-name-field')),
      'Pixel',
    );
    await tester.tap(find.byKey(const ValueKey('sync-name-save')));
    await until(
      () =>
          find.byType(AlertDialog).evaluate().isEmpty &&
          find.text('Pixel').evaluate().length == 1,
    );
    expect(find.text('Pixel'), findsOneWidget);
    await tester.runAsync(() async {
      expect((await SyncPeers(a.db).byId('phone-id'))!.name, 'Pixel');
    });

    // This device.
    await tester.tap(find.byKey(const ValueKey('sync-rename-this')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('sync-name-field')),
      'Desk',
    );
    await tester.tap(find.byKey(const ValueKey('sync-name-save')));
    await until(
      () =>
          find.byType(AlertDialog).evaluate().isEmpty &&
          DeviceName.instance.value == 'Desk',
    );
    expect(DeviceName.instance.value, 'Desk');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sync-this-device')),
        matching: find.text('Desk'),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await s.stop();
      await a.db.close();
      await tmp.delete(recursive: true);
    });
  });
}
