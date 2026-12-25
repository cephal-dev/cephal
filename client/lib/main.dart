import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/components/app_lock_gate.dart';
import 'package:Cephal/components/recorder_panel.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/services/native_capture_backend.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/data_folder_startup.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:Cephal/services/local_notifications_backend.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/background_sync.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/device_name.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/fill/fill_app.dart';
import 'package:Cephal/vault/fill/fill_store.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_auto_lock.dart';
import 'package:Cephal/voice/background_voice_note.dart';
import 'package:Cephal/voice/transcription_queue.dart';
import 'package:Cephal/voice/transcriber.dart';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:provider/provider.dart';

/// The other start of the app: the vault over another app, to fill or save a
/// password (FR-11.18), opened by Android (`VaultFillActivity.kt`).
@pragma('vm:entry-point')
Future<void> vaultFill() => runVaultFill();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid || Platform.isIOS) {
    // Use normal sqflite
    // databaseFactory = databaseFactory; // default, no override needed
  } else if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    // Use FFI version
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await carryOverLinuxSettings();
  final localeProvider = LocaleProvider();
  await localeProvider.load();
  await CalendarSettings.instance.load();
  await AddButtonSettings.instance.load();
  // On desktop the database lives in one fixed folder, whatever directory the
  // app is started from (FR-11.12); nothing may open it before this.
  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    await useFixedDataFolder(localeProvider.locale);
  }
  await AttachmentStore.init();
  // Remove the speech models the app no longer offers; no need to wait.
  SpeechModel.removeRetired(AttachmentStore.instance.baseDir);
  // Copy media added before attachments were managed (FR-2.11); no need to wait.
  BlockDatabase.instance.database
      .then(AttachmentStore.instance.migrateLegacy)
      .catchError((Object e) {
        debugPrint('Attachment migration failed: $e');
        return 0;
      });
  // Erase what has been in the trash, and the versions kept, for 30 days
  // (FR-2.13, FR-2.14); no need to wait.
  BlockDatabase.instance.database
      .then((_) async {
        await TrashService.instance.purgeExpired();
        await NoteVersions.instance.purgeExpired();
      })
      .catchError((Object e) {
        debugPrint('Trash and history purge failed: $e');
      });
  // The app lock (FR-11.11), read before the first frame so a locked app
  // never shows its notes.
  final appLock = AppLockService();
  await appLock.load();
  AppLockService.current = appLock;
  QuickNoteShortcut.blocked = () => appLock.locked;
  // The daily backup (FR-11.8): settings now, first check a few seconds after
  // the home screen is up.
  // The local notifications of the due dates of tasks (FR-3.22).
  final reminders = TaskReminders(
    backend: LocalNotificationsBackend(
      locale: () => currentLocale(localeProvider),
    ),
    locale: () => currentLocale(localeProvider),
  );
  await reminders.load();
  TaskReminders.current = reminders;
  reminders.start();

  // The text of images, PDFs and files that came by sync or never got it
  // (#191).
  MediaIndexer.start();

  final autoBackup = AutoBackupService.forApp();
  await autoBackup.load();
  autoBackup.start();

  // Semantic search (FR-7.8): off unless the user turned it on; then the
  // model starts in the background and the index catches up.
  final semantic = SemanticIndex.instance;
  semantic.init().catchError((Object e) {
    debugPrint('Semantic index start failed: $e');
  });
  await DeviceName.instance.load();
  // Sync (FR-12.x): runs only once a device is paired; the pairing screen
  // starts it otherwise.
  final sync = SyncService(
    database: () => BlockDatabase.instance.database,
    keys: SecureKeyStore(await getDatabasesPath()),
    discovery: BonsoirNetworkDiscovery(),
    recoveredTitle:
        () =>
            lookupAppLocalizations(currentLocale(localeProvider)).syncRecovered,
    deviceName: () => DeviceName.instance.value,
  );
  SyncService.instance = sync;
  // The vault (FR-11.17): read when its page opens, locked with the app, and
  // by itself when it is not used.
  final vault = Vault(
    database: () => BlockDatabase.instance.database,
    deviceName: () => DeviceName.instance.value,
    identity: sync.loadIdentity,
    keys: DeviceKeys(),
  );
  await VaultAutoLock.load();
  VaultAutoLock(vault);
  appLock.addListener(() {
    if (appLock.locked) vault.lock();
  });
  Vault.current = vault;
  if (Platform.isAndroid) {
    FillStore.serve(() => BlockDatabase.instance.database);
  }
  unawaited(
    vault.look().catchError((Object e) => debugPrint('No vault read: $e')),
  );
  // Blocks received from a newer version before this update: those whose
  // type this version knows now get their search entries (FR-12.9).
  BlockDatabase.instance.database
      .then((db) => SyncApplier.of(db).catchUpAfterUpdate())
      .catchError((Object e) {
        debugPrint('Catching up after the update failed: $e');
        return 0;
      });
  sync.startIfPaired().catchError((Object e) {
    debugPrint('Sync start failed: $e');
  });
  // A phone stops the search and the announcement while the app is in the
  // background, and iOS takes back the socket the other devices connect to:
  // all three start again when it comes back (#236).
  if (Platform.isAndroid || Platform.isIOS) {
    var away = false;
    AppLifecycleListener(
      onPause: () => away = true,
      onResume: () {
        if (!away) return;
        away = false;
        unawaited(sync.refreshDiscovery(rebind: true));
      },
    );
  }
  // The global capture shortcut and the tray (FR-9.9), on desktop.
  final capture = GlobalCapture(
    backend: NativeCaptureBackend(),
    labels: () {
      final l10n = lookupAppLocalizations(currentLocale(localeProvider));
      return (
        open: l10n.captureTrayOpen,
        newNote: l10n.newNote,
        voiceNote: l10n.captureTrayVoiceNote,
        stopVoiceNote: l10n.captureTrayStopVoiceNote,
        savingVoiceNote: l10n.captureTraySavingVoiceNote,
        quit: l10n.captureTrayQuit,
      );
    },
    // A voice note from the tray or its shortcut, the window left closed.
    voice: BackgroundVoiceNote(
      title: (now) {
        final locale = currentLocale(localeProvider);
        final l10n = lookupAppLocalizations(locale);
        final tag = locale.toString();
        return l10n.voiceNoteTitle(
          '${DateFormat.yMMMd(tag).format(now)} '
          '${DateFormat.Hm(tag).format(now)}',
        );
      },
    ),
  );
  if (capture.desktop) {
    await capture.load();
    GlobalCapture.current = capture;
    capture.blocked = () => appLock.locked;
    localeProvider.addListener(capture.refreshLabels);
    capture.start().catchError((Object e) {
      debugPrint('Global capture start failed: $e');
    });
  }
  // In the background on a phone (step 7 of the sync design): a periodic
  // task while a device is paired.
  BackgroundSync.attach(sync).catchError((Object e) {
    debugPrint('Background sync setup failed: $e');
  });
  // The recordings whose text was not finished when the app was last closed
  // (FR-9.7), once the app has started.
  Timer(
    const Duration(seconds: 5),
    () => TranscriptionQueue.instance.resume().catchError((Object e) {
      debugPrint('Resuming the transcriptions failed: $e');
    }),
  );
  // The licences of the spell check dictionaries shipped (FR-3.25).
  LicenseRegistry.addLicense(_dictionaryLicences);
  LicenseRegistry.addLicense(_rustLicences);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => ThemeProvider()..load()),
        ChangeNotifierProvider.value(value: localeProvider),
        ChangeNotifierProvider.value(value: appLock),
        ChangeNotifierProvider.value(value: autoBackup),
        ChangeNotifierProvider.value(value: reminders),
        ChangeNotifierProvider.value(value: semantic),
      ],
      child: const Cephal(),
    ),
  );
}

/// The language in use: the one the user chose, else the system's.
Locale currentLocale(LocaleProvider provider) {
  final chosen = provider.locale;
  if (chosen != null) return chosen;
  final system = WidgetsBinding.instance.platformDispatcher.locale;
  return AppLocalizations.supportedLocales.any(
        (l) => l.languageCode == system.languageCode,
      )
      ? Locale(system.languageCode)
      : const Locale('en');
}

class Cephal extends StatelessWidget {
  const Cephal({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      locale: context.watch<LocaleProvider>().locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProvider.themeMode,
      // The lock screen covers every page and dialog (FR-11.11).
      // The recorder of a voice note from the tray or its shortcut (FR-9.9)
      // over everything: it shows no note, the lock screen may stay below.
      builder:
          (context, child) => RecorderPanelLayer(
            capture: GlobalCapture.current,
            child: AppLockGate(child: child!),
          ),
      //home: HomePage(),
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => HomeStateManager()),
          Provider(
            create: (ctx) => NavigationService(ctx.read<HomeStateManager>()),
          ),
          Provider(create: (_) => MediaPickerService()),
          Provider(create: (_) => ShareHandlerService()),
        ],
        child: HomePage(),
      ),
    );
  }
}

/// The licence of each dictionary fetched into `assets/dictionaries/`; none
/// when they were not fetched.
Stream<LicenseEntry> _dictionaryLicences() async* {
  for (final (name, package) in const [
    ('README_fr.txt', 'French dictionary (Grammalecte)'),
    ('README_en_US.txt', 'English dictionary (SCOWL)'),
  ]) {
    try {
      final text = await rootBundle.loadString('assets/dictionaries/$name');
      yield LicenseEntryWithLineBreaks([package], text);
    } catch (_) {
      // Not shipped in this build.
    }
  }
}

/// The licences of the Rust libraries of the encryption (`rust/`).
Stream<LicenseEntry> _rustLicences() async* {
  final text = await rootBundle.loadString('assets/licences/rust.txt');
  yield LicenseEntryWithLineBreaks(['RustCrypto and its libraries'], text);
}
