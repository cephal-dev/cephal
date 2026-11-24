import 'package:flutter/material.dart';

/// The look of Cephal: a deep green ink on warm paper, with an amber accent
/// for folders. Every widget reads its colors from [ColorScheme]: no
/// hard-coded black, white or grey, so both themes stay in step.
class AppTheme {
  AppTheme._();

  static const _green = Color(0xFF1E3A2F);

  static final ColorScheme lightScheme = ColorScheme.fromSeed(
    seedColor: _green,
    brightness: Brightness.light,
  ).copyWith(
    primary: _green,
    onPrimary: const Color(0xFFFFFFFF),
    primaryContainer: const Color(0xFFD3E8DB),
    onPrimaryContainer: const Color(0xFF0E241A),
    secondary: const Color(0xFF8F5A16),
    onSecondary: const Color(0xFFFFFFFF),
    secondaryContainer: const Color(0xFFF7E2C2),
    onSecondaryContainer: const Color(0xFF3A2405),
    tertiary: const Color(0xFF3F5F7A),
    tertiaryContainer: const Color(0xFFD5E4F3),
    onTertiaryContainer: const Color(0xFF0F2436),
    surface: const Color(0xFFFAF8F3),
    onSurface: const Color(0xFF1D2320),
    onSurfaceVariant: const Color(0xFF59615C),
    surfaceContainerLowest: const Color(0xFFFFFFFF),
    surfaceContainerLow: const Color(0xFFF4F1EA),
    surfaceContainer: const Color(0xFFEFEBE3),
    surfaceContainerHigh: const Color(0xFFE9E5DC),
    surfaceContainerHighest: const Color(0xFFE3DED4),
    surfaceTint: Colors.transparent,
    outline: const Color(0xFF878D88),
    outlineVariant: const Color(0xFFDCD7CC),
  );

  static final ColorScheme darkScheme = ColorScheme.fromSeed(
    seedColor: _green,
    brightness: Brightness.dark,
  ).copyWith(
    primary: const Color(0xFF9CD3B5),
    onPrimary: const Color(0xFF0A2A1C),
    primaryContainer: const Color(0xFF244538),
    onPrimaryContainer: const Color(0xFFCDEBDA),
    secondary: const Color(0xFFE6B877),
    onSecondary: const Color(0xFF3A2405),
    secondaryContainer: const Color(0xFF4E3612),
    onSecondaryContainer: const Color(0xFFFBE2BE),
    tertiary: const Color(0xFFA9C9E6),
    tertiaryContainer: const Color(0xFF29435A),
    onTertiaryContainer: const Color(0xFFD5E4F3),
    surface: const Color(0xFF141816),
    onSurface: const Color(0xFFE2E6E3),
    onSurfaceVariant: const Color(0xFFA8B1AC),
    surfaceContainerLowest: const Color(0xFF0F1211),
    surfaceContainerLow: const Color(0xFF191E1B),
    surfaceContainer: const Color(0xFF1D2320),
    surfaceContainerHigh: const Color(0xFF242A27),
    surfaceContainerHighest: const Color(0xFF2D3430),
    surfaceTint: Colors.transparent,
    outline: const Color(0xFF7A847E),
    outlineVariant: const Color(0xFF353D39),
  );

  static ThemeData get lightTheme => _build(lightScheme);
  static ThemeData get darkTheme => _build(darkScheme);

  static ThemeData _build(ColorScheme scheme) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
    );
    final text = base.textTheme.copyWith(
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
        iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        actionsIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),

      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),

      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        focusElevation: 3,
        hoverElevation: 4,
        highlightElevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),

      listTileTheme: ListTileThemeData(
        shape: rounded,
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        horizontalTitleGap: 12,
        subtitleTextStyle: text.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),

      cardTheme: CardThemeData(
        color:
            scheme.brightness == Brightness.light
                ? scheme.surfaceContainerLowest
                : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface),
        iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 18),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),

      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: scheme.outlineVariant),
            ),
          ),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),

      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.25),
        selectionHandleColor: scheme.primary,
      ),
    );
  }
}
