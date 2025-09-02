import 'package:flutter/material.dart';

// Import your editor widget
import 'package:client/editor.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter WYSIWYG Demo',
      home: Editor(), // comes from editor.dart
    );
  }
}
