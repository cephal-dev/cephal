import 'dart:io';

import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// The "Devices and sync" page: a device nearby, paired from the page, the
/// code shown, then listed as paired.
void main() {
  sqfliteFfiInit();

  testWidgets('a device nearby is paired from the page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    late Directory tmp;
    late Replica a, b;
    late SyncService sa, sb;
    await tester.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('cephal_devices_page_');
      AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
      a = await Replica.open(tmp, 'a');
      b = await Replica.open(tmp, 'b');
      final network = LocalNetwork();
      SyncService service(Replica r, String name) => SyncService(
        database: () async => r.db,
        keys: MemoryKeyStore(),
        discovery: LocalDiscovery(network),
        recoveredTitle: () => 'Recovered',
        deviceName: () => name,
        // Ports the system picks: nothing to guess, no connection left
        // pending at the end (a refused one takes seconds on Windows).
        portPool: const [],
      );
      sa = service(a, 'computer');
      sb = service(b, 'phone');
      // The phone shows its pairing screen and confirms when asked.
      await sb.openPairing();
      sb.incomingPairings.listen((pairing) => pairing.answer(true));
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SyncDevicesPage(service: sa),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
    }

    await settle();
    expect(find.text('No device paired yet.'), findsOneWidget);
    final phoneId = sb.identity!.id;
    expect(find.byKey(ValueKey('sync-nearby-$phoneId')), findsOneWidget);

    await tester.tap(find.text('Pair'));
    await settle();
    final code = tester.widget<Text>(
      find.byKey(const ValueKey('sync-pairing-code')),
    );
    expect(code.data, matches(RegExp(r'^\d{3} \d{3}$')));
    expect(find.text('Pair with phone'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sync-codes-match')));
    for (
      var i = 0;
      i < 100 && find.text('Paired with phone').evaluate().isEmpty;
      i++
    ) {
      await settle();
    }
    expect(find.text('Paired with phone'), findsOneWidget);
    expect(find.byKey(ValueKey('sync-peer-$phoneId')), findsOneWidget);
    expect(find.text('On this network'), findsOneWidget);

    await tester.runAsync(() async {
      expect((await SyncPeers(b.db).all()).single.name, 'computer');
    });
    // The first session, started from the page, ends.
    for (
      var i = 0;
      i < 200 && (sa.syncing.isNotEmpty || sb.syncing.isNotEmpty);
      i++
    ) {
      await settle();
    }
    expect(sa.syncing, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await sa.stop();
      await sb.stop();
      await a.db.close();
      await b.db.close();
      await tmp.delete(recursive: true);
    });
  });
}
