import 'dart:io';

import 'package:client/services/home_state_manager.dart';
import 'package:client/services/media_picker_service.dart';
import 'package:client/services/navigation_service.dart';
import 'package:client/services/share_handler_service.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:provider/provider.dart';

import 'package:client/home.dart';
import 'package:client/theme/theme_config.dart';
import 'package:client/theme/theme_provider.dart';

void main() {
  if (Platform.isAndroid || Platform.isIOS) {
    // Use normal sqflite
    // databaseFactory = databaseFactory; // default, no override needed
  } else if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    // Use FFI version
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  runApp(
    ChangeNotifierProvider(
      create: (context) => ThemeProvider(),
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
      title: 'Cephal',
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
