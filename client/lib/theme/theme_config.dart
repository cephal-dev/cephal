import 'package:flutter/material.dart';

class AppTheme {
  // static const _primary = Color(0xFF4285F4); // Google Blue
  static const _primary = Color(0xFF1E3A2F);
  static const _accent = Color(0xFFC8893A);
  // static const _secondary = Color(0xFF34A853); // Google Green
  static const _surface = Color(0xFFF5F0E8);
  static const _error = Color(0xFFB00020);
  static const _white = Color(0xFFFFFFFF);
  static const _surfaceVariant = Color(0xFFEDE8DE);
  static const _onSurfaceVariant = Color(0xFF3D5A4F);

  static ThemeData get lightTheme {
    /*
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _accent,
      brightness: Brightness.light,
      // primary: _primary,
      surface: _surface,
      onSurface: _primary,
      // secondary: _secondary,
      // error: _error,
    );
    */

    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: _primary,
      onPrimary: _surface,
      secondary: _accent,
      onSecondary: _white,
      error: _error,
      onError: _white,
      surface: _surface,
      onSurface: _primary,
      surfaceContainerHighest: _surfaceVariant,
      onSurfaceVariant: _onSurfaceVariant,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,

      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        elevation: 0,
        centerTitle: false,
      ),

      scaffoldBackgroundColor: colorScheme.surface,

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
      ),

      iconTheme: const IconThemeData(color: Colors.black),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        tileColor: Colors.grey[50],
      ),

      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        margin: EdgeInsets.zero,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colorScheme.primary,
        selectionColor: colorScheme.primary.withValues(alpha: 0.3),
        selectionHandleColor: colorScheme.primary,
      ),
    );
  }

  static ThemeData get darkTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primary,
      brightness: Brightness.dark,
      primary: _primary,
      // secondary: _secondary,
      error: _error,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,

      scaffoldBackgroundColor: colorScheme.surface,

      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        centerTitle: false,
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
      ),

      iconTheme: const IconThemeData(color: Colors.white),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        tileColor: const Color(0xFF2D2D2D),
      ),

      cardTheme: CardThemeData(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: Color(0xFF1E1E1E),
        surfaceTintColor: Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colorScheme.primary,
        selectionColor: colorScheme.primary.withValues(alpha: 0.3),
        selectionHandleColor: colorScheme.primary,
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
    return const TextStyle(fontSize: 16, height: 1.4, color: Colors.black);
  }

  static TextStyle get editorBodyStyleDark {
    return const TextStyle(fontSize: 16, height: 1.4, color: Colors.white);
  }
}
