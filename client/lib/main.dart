import 'dart:io';

import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/theme/theme_provider.dart';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:provider/provider.dart';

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
  await AttachmentStore.init();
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
  final localeProvider = LocaleProvider();
  await localeProvider.load();
  // The daily backup (FR-11.8): settings now, first check a few seconds after
  // the home screen is up.
  final autoBackup = AutoBackupService.forApp();
  await autoBackup.load();
  autoBackup.start();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => ThemeProvider()),
        ChangeNotifierProvider.value(value: localeProvider),
        ChangeNotifierProvider.value(value: autoBackup),
      ],
      child: const Cephal(),
    ),
  );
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
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProvider.themeMode,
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
