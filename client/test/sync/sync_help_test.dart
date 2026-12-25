import 'dart:io';

import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/components/sync_help.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// What the "Devices and sync" page says when no device is found.
late Directory tmp;
late Replica replica;

/// A computer without Avahi, until [installed].
class _NoAvahi extends LocalDiscovery {
  _NoAvahi() : super(LocalNetwork());

  bool installed = false;

  @override
  Future<void> start({
    required String id,
    required String platform,
    required int port,
  }) async {
    if (!installed) {
      throw Exception(
        'org.freedesktop.DBus.Error.ServiceUnknown: The name '
        'org.freedesktop.Avahi was not provided by any .service files',
      );
    }
    return super.start(id: id, platform: platform, port: port);
  }
}

SyncService _service(Discovery discovery) => SyncService(
  database: () async => replica.db,
  keys: MemoryKeyStore(),
  discovery: discovery,
  recoveredTitle: () => 'Recovered',
  deviceName: () => 'this',
  portPool: const [],
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

Future<SyncService> _open(WidgetTester tester, Discovery discovery) async {
  tester.view.physicalSize = const Size(393, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_sync_help_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    replica = await Replica.open(tmp, 'a');
  });
  final service = _service(discovery);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SyncDevicesPage(service: service),
    ),
  );
  await _settle(tester);
  return service;
}

Future<void> _close(WidgetTester tester, SyncService service) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    await service.stop();
    await replica.db.close();
    await tmp.delete(recursive: true);
  });
}

void main() {
  sqfliteFfiInit();
  final denied = find.byKey(const ValueKey('sync-denied'));
  final help = find.byKey(const ValueKey('sync-help'));
  final cannotStart = find.byKey(const ValueKey('sync-cannot-start'));
  final settings = find.byKey(const ValueKey('sync-open-settings'));
  final looking = find.byType(CircularProgressIndicator);

  tearDown(() => SyncHelpPlatform.forTesting = null);

  testWidgets('an iPhone kept from the local network says so, until it is '
      'allowed', (tester) async {
    SyncHelpPlatform.forTesting = SyncHelpPlatform.ios;
    final discovery = LocalDiscovery(LocalNetwork())..isDenied = true;
    final service = await _open(tester, discovery);
    expect(denied, findsOneWidget);
    expect(settings, findsOneWidget);
    expect(looking, findsNothing, reason: 'nothing can be found');
    await tester.pump(SyncHelp.after);
    expect(help, findsNothing, reason: 'the cause is known');

    // Allowed in the settings of the phone: noticed without leaving the page.
    discovery.isDenied = false;
    await tester.pump(SyncService.deniedRetry);
    await _settle(tester);
    expect(denied, findsNothing);
    expect(looking, findsOneWidget);
    await _close(tester, service);
  });

  testWidgets('nothing found for 10 seconds: what to check', (tester) async {
    SyncHelpPlatform.forTesting = SyncHelpPlatform.computer;
    final network = LocalNetwork();
    final service = await _open(tester, LocalDiscovery(network));
    expect(looking, findsOneWidget);
    expect(help, findsNothing);
    await tester.pump(SyncHelp.after);
    await tester.pump();
    expect(help, findsOneWidget);
    expect(find.textContaining('On an iPhone or iPad'), findsOneWidget);
    expect(find.textContaining('firewall'), findsOneWidget);
    expect(settings, findsNothing);

    // Another device comes: it takes the place of the help.
    final other = LocalDiscovery(network);
    await tester.runAsync(
      () => other.start(id: 'other-device', platform: 'ios', port: 1),
    );
    await _settle(tester);
    expect(help, findsNothing);
    expect(find.text('Pair'), findsOneWidget);
    await _close(tester, service);
  });

  testWidgets('without Avahi, the page says what to install, and tries again', (
    tester,
  ) async {
    final discovery = _NoAvahi();
    final service = await _open(tester, discovery);
    expect(cannotStart, findsOneWidget);
    expect(find.text('sudo apt install avahi-daemon'), findsOneWidget);
    expect(find.textContaining('freedesktop'), findsNothing);
    expect(looking, findsNothing);

    discovery.installed = true;
    await tester.tap(find.byKey(const ValueKey('sync-retry')));
    await _settle(tester);
    expect(cannotStart, findsNothing);
    expect(looking, findsOneWidget);
    await _close(tester, service);
  });

  test('the refusal of Apple\'s systems is told from other errors', () {
    PlatformException error(Object? details) => PlatformException(
      code: 'broadcastError',
      message: 'Bonsoir has encountered an error',
      details: details,
    );
    expect(BonsoirNetworkDiscovery.isDenial(error(-65570)), isTrue);
    expect(BonsoirNetworkDiscovery.isDenial(error(-65563)), isFalse);
    expect(BonsoirNetworkDiscovery.isDenial(StateError('x')), isFalse);
  });
}
