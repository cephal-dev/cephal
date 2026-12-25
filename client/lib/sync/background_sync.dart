import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_service.dart';

/// Sync while the app is in the background on a phone (sync design §7.4,
/// step 7): a periodic Android WorkManager task, at least 15 minutes apart
/// on an unmetered network, and an iOS `BGAppRefreshTask`, run when iOS
/// chooses. Each run looks for the paired devices on the network for a
/// short while and has one session with each one it finds.
///
/// The task is scheduled while a device is paired and cancelled when none
/// is left. When it runs in a process where the app is alive, it asks the
/// app's own [SyncService] to sync instead of starting a second one.
class BackgroundSync {
  BackgroundSync._();

  /// The task's name: the Android unique work name and the iOS identifier
  /// (`BGTaskSchedulerPermittedIdentifiers`, `AppDelegate.swift`).
  static const task = 'fr.cephal.cephal.sync';

  static const frequency = Duration(minutes: 15);

  /// The name of the app's port, through which a background run asks it.
  static const _portName = 'cephal.sync.foreground';

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// How long a run may take: iOS gives about 30 seconds.
  static Duration get budget =>
      !kIsWeb && Platform.isIOS
          ? const Duration(seconds: 25)
          : const Duration(minutes: 2);

  static bool? _scheduled;

  /// In the app, at start-up: answers a background run in this process,
  /// and keeps the task scheduled while a device is paired.
  static Future<void> attach(SyncService service) async {
    if (!supported) return;
    _serve(service);
    try {
      await Workmanager().initialize(callbackDispatcher);
    } catch (e) {
      debugPrint('background sync unavailable: $e');
      return;
    }
    service.addListener(() => unawaited(_follow(service)));
    final db = await service.database();
    await _setScheduled(!await SyncPeers(db).isEmpty());
  }

  static void _serve(SyncService service) {
    IsolateNameServer.removePortNameMapping(_portName);
    final port = ReceivePort();
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
    port.listen((message) async {
      if (message is! SendPort) return;
      try {
        if (service.running) await service.syncNow().timeout(budget);
      } catch (e) {
        debugPrint('background sync in the app failed: $e');
      }
      message.send(true);
    });
  }

  static Future<void> _follow(SyncService service) =>
      _setScheduled(service.peers.isNotEmpty);

  static Future<void> _setScheduled(bool on) async {
    if (_scheduled == on) return;
    _scheduled = on;
    try {
      if (on) {
        await Workmanager().registerPeriodicTask(
          task,
          task,
          frequency: frequency,
          constraints: Constraints(networkType: NetworkType.unmetered),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        );
      } else {
        await Workmanager().cancelByUniqueName(task);
      }
    } catch (e) {
      _scheduled = null;
      debugPrint('background sync scheduling failed: $e');
    }
  }

  /// One run in the background: through the app when it is alive in this
  /// process, else with a [SyncService] of its own.
  static Future<bool> run() async {
    final app = IsolateNameServer.lookupPortByName(_portName);
    if (app != null) {
      final reply = ReceivePort();
      app.send(reply.sendPort);
      try {
        await reply.first.timeout(budget + const Duration(seconds: 5));
      } on TimeoutException {
        // The app did not answer: frozen, or gone meanwhile.
      } finally {
        reply.close();
      }
      return true;
    }

    await AttachmentStore.init();
    final prefs = await SharedPreferences.getInstance();
    // The user's choice (`LocaleProvider`), else the system's.
    final language =
        prefs.getString('locale') ??
        PlatformDispatcher.instance.locale.languageCode;
    final locale =
        AppLocalizations.supportedLocales
            .where((l) => l.languageCode == language)
            .firstOrNull ??
        const Locale('en');
    final service = SyncService(
      database: () => BlockDatabase.instance.database,
      keys: SecureKeyStore(await getDatabasesPath()),
      discovery: BonsoirNetworkDiscovery(),
      recoveredTitle: () => lookupAppLocalizations(locale).syncRecovered,
      deviceName: () => DeviceIdentity.defaultName,
      createKey: false,
    );
    await runWith(service, budget: budget);
    return true;
  }

  /// Starts [service], has one session with each paired device it finds
  /// within [budget], and stops it. Returns the ids of the devices synced.
  static Future<Set<String>> runWith(
    SyncService service, {
    required Duration budget,
    Duration grace = const Duration(seconds: 3),
  }) async {
    final synced = <String>{};
    final db = await service.database();
    if (await SyncPeers(db).isEmpty()) return synced;
    await service.start();
    if (!service.running) return synced;

    final pending = {for (final p in service.peers) p.id};
    final allDone = Completer<void>();
    void check() {
      if (pending.isEmpty && !allDone.isCompleted) allDone.complete();
    }

    final listening = service.synced.listen((id) {
      synced.add(id);
      pending.remove(id);
      check();
    });
    // The device with the smaller id starts a session when it sees the
    // other (`SyncService`); this one starts first only when its id is the
    // smaller. Otherwise it waits [grace] for the other, which may still
    // hold this device as seen and not start, then starts itself. A
    // session refused as `busy` (both at once) is tried again.
    final me = service.identity!.id;
    final seenAt = <String, DateTime>{};
    final attempts = <String, int>{};
    final end = DateTime.now().add(budget);
    try {
      while (!allDone.isCompleted && DateTime.now().isBefore(end)) {
        final now = DateTime.now();
        for (final id in [...pending]) {
          // Found, or reached before at an address it remembers (#236).
          if (!service.canTry(id) || service.syncing.contains(id)) {
            continue;
          }
          final seen = seenAt[id] ??= now;
          final tries = attempts[id] ?? 0;
          if (tries >= 3) continue;
          final first = me.compareTo(id) < 0 ? Duration.zero : grace;
          final wait = first + const Duration(seconds: 1) * tries;
          if (now.difference(seen) < wait) continue;
          attempts[id] = tries + 1;
          unawaited(service.syncWith(id));
        }
        await Future.any([
          allDone.future,
          Future<void>.delayed(const Duration(milliseconds: 250)),
        ]);
      }
    } finally {
      await listening.cancel();
      await service.stop();
    }
    return synced;
  }
}

/// The entry point of the background task: a new isolate, with no `main`.
@pragma('vm:entry-point')
void callbackDispatcher() {
  // The only task of the app; iOS names it by its identifier, Android by
  // its task name, both [BackgroundSync.task].
  Workmanager().executeTask((task, inputData) async {
    try {
      return await BackgroundSync.run();
    } catch (e) {
      debugPrint('background sync failed: $e');
      // Not retried at once: the next periodic run comes anyway.
      return true;
    }
  });
}
