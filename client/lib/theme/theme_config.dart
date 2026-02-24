import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData get lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF4285F4), // Google Blue
        secondary: Color(0xFF34A853), // Google Green
        surface: Color(0xFFF5F5F5),
        error: Color(0xFFEA4335), // Google Red
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: Colors.black,
        onSurfaceVariant: Colors.black,
        onError: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF4285F4),
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Color(0xFF4285F4),
        foregroundColor: Colors.white,
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.black),
        displayMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.black),
        displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black),
        headlineMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black),
        headlineSmall: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black),
        titleLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black),
        bodyLarge: TextStyle(fontSize: 16, color: Colors.black),
        bodyMedium: TextStyle(fontSize: 14, color: Colors.black),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4), width: 2.0),
        ),
        hintStyle: const TextStyle(color: Color(0xFF9E9E9E)),
      ),
      iconTheme: const IconThemeData(color: Colors.black),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        tileColor: Colors.grey[50],
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFF4285F4),
        selectionColor: Color(0xFF4285F4),
        selectionHandleColor: Color(0xFF4285F4),
      ),
    );
  }

  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF4285F4),
        secondary: Color(0xFF34A853),
        surface: Color(0xFF121212),
        error: Color(0xFFEA4335),
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: Colors.white,
        onSurfaceVariant: Colors.white,
        onError: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF1E1E1E),
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Color(0xFF4285F4),
        foregroundColor: Colors.white,
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white),
        displayMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
        displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white),
        headlineMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        headlineSmall: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
        titleLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        bodyLarge: TextStyle(fontSize: 16, color: Colors.white),
        bodyMedium: TextStyle(fontSize: 14, color: Colors.white),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: const BorderSide(color: Color(0xFF4285F4), width: 2.0),
        ),
        hintStyle: const TextStyle(color: Color(0xFF9E9E9E)),
      ),
      iconTheme: const IconThemeData(color: Colors.white),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        tileColor: const Color(0xFF2D2D2D),
      ),
      cardTheme: CardThemeData(
        color: Color(0xFF1E1E1E),
        surfaceTintColor: Color(0xFF1E1E1E),
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Color(0xFF1E1E1E),
        surfaceTintColor: Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFF4285F4),
        selectionColor: Color(0xFF4285F4),
        selectionHandleColor: Color(0xFF4285F4),
      ),
    );
  }

  // Editor-specific styles
  static TextStyle get editorHeader1Style {
    return const TextStyle(
      fontSize: 30,
      height: 2.0,
      fontWeight: FontWeight.bold,
      color: Color(0xFF4285F4),
    );
  }

  static TextStyle get editorHeader2Style {
    return const TextStyle(
      fontSize: 25,
      height: 1.8,
      fontWeight: FontWeight.bold,
      color: Color(0xFF34A853),
    );
  }

  static TextStyle get editorHeader3Style {
    return const TextStyle(
      fontSize: 20,
      height: 1.5,
      fontWeight: FontWeight.bold,
      color: Color(0xFFEA4335),
    );
  }

  static TextStyle get editorBodyStyle {
    return const TextStyle(
      fontSize: 16,
      height: 1.4,
      color: Colors.black,
    );
  }

  static TextStyle get editorBodyStyleDark {
    return const TextStyle(
      fontSize: 16,
      height: 1.4,
      color: Colors.white,
    );
  }
}