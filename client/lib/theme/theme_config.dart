import 'package:flutter/material.dart';

class AppTheme {
  static const _primary = Color(0xFF1E3A2F);
  // static const _secondary = Color(0xFFC8893A);
  // static const _surface = Color(0xFFF5F0E8);
  // static const _error = Color(0xFFB00020);
  static const _white = Color(0xFFFFFFFF);
  // static const _surfaceVariant = Color(0xFFEDE8DE);
  // static const _onSurfaceVariant = Color(0xFF3D5A4F);

  static ThemeData get lightTheme {
    /*
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: _primary,
      onPrimary: _surface,
      secondary: _secondary,
      onSecondary: _white,
      error: _error,
      onError: _white,
      surface: _surface,
      onSurface: _primary,
      surfaceContainerHighest: _surfaceVariant,
      onSurfaceVariant: _onSurfaceVariant,
    );
    */

    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primary,
      primary: _primary,
      brightness: Brightness.light,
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
    /*
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: _primary,
      onPrimary: _surface,
      secondary: _secondary,
      onSecondary: _white,
      error: _error,
      onError: _white,
      surface: _surface,
      onSurface: _primary,
      surfaceContainerHighest: _surfaceVariant,
      onSurfaceVariant: _onSurfaceVariant,
    );
    */

    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primary,
      brightness: Brightness.dark,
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
        cursorColor: _white,
        selectionColor: colorScheme.primary.withValues(alpha: 0.3),
        selectionHandleColor: _white,
      ),
    );
  }
}
