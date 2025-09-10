import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:client/home.dart';

void main() {
  sqfliteFfiInit();
   if (Platform.isAndroid || Platform.isIOS) {
    // Use normal sqflite
    // databaseFactory = databaseFactory; // default, no override needed
  } else if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    // Use FFI version
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Cephal',
      home: HomePage(),
    );
  }
}

