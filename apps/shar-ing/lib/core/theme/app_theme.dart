import 'dart:io';

import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const Color androidSeedColor = Color(0xFF0F766E);
  static const Color macOsAccentLight = Color(0xFF007AFF);
  static const Color macOsAccentDark = Color(0xFF0A84FF);

  /// Native macOS desktop typography scale (13pt standard body, 11pt secondary,
  /// 14pt section titles) while preserving system accessibility text scaling.
  static TextTheme _macOsTextTheme(TextTheme base) {
    return base.copyWith(
      headlineMedium: base.headlineMedium?.copyWith(fontSize: 22),
      headlineSmall: base.headlineSmall?.copyWith(fontSize: 18),
      titleLarge: base.titleLarge?.copyWith(fontSize: 16),
      titleMedium: base.titleMedium?.copyWith(fontSize: 14),
      titleSmall: base.titleSmall?.copyWith(fontSize: 13),
      bodyLarge: base.bodyLarge?.copyWith(fontSize: 13),
      bodyMedium: base.bodyMedium?.copyWith(fontSize: 12.5),
      bodySmall: base.bodySmall?.copyWith(fontSize: 11.5),
      labelLarge: base.labelLarge?.copyWith(fontSize: 12.5),
      labelMedium: base.labelMedium?.copyWith(fontSize: 11.5),
      labelSmall: base.labelSmall?.copyWith(fontSize: 10.5),
    );
  }

  static ThemeData light() {
    final isMac = Platform.isMacOS;
    if (isMac) {
      final base = ColorScheme.fromSeed(
        seedColor: macOsAccentLight,
        brightness: Brightness.light,
      );
      final scheme = base.copyWith(
        primary: macOsAccentLight,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE5F1FF),
        onPrimaryContainer: const Color(0xFF004A99),
        surface: Colors.white,
        surfaceContainerLow: const Color(0xFFF5F5F7),
        surfaceContainer: const Color(0xFFF2F2F7),
        outlineVariant: const Color(0xFFE5E5EA),
      );
      final baseTheme = ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        visualDensity: VisualDensity.compact,
      );
      return baseTheme.copyWith(
        textTheme: _macOsTextTheme(baseTheme.textTheme),
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF1D1D1F),
          elevation: 0,
        ),
        listTileTheme: const ListTileThemeData(
          dense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xFFF7F7F9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFFE5E5EA), width: 1),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFFF2F2F7),
          selectedColor: const Color(0xFFE5F1FF),
          side: const BorderSide(color: Color(0xFFE5E5EA)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      );
    }

    final scheme = ColorScheme.fromSeed(
      seedColor: androidSeedColor,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final isMac = Platform.isMacOS;
    if (isMac) {
      final base = ColorScheme.fromSeed(
        seedColor: macOsAccentDark,
        brightness: Brightness.dark,
      );
      final scheme = base.copyWith(
        primary: macOsAccentDark,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFF0A3A66),
        onPrimaryContainer: const Color(0xFFD6EBFF),
        surface: const Color(0xFF1E1E1E),
        surfaceContainerLow: const Color(0xFF252527),
        surfaceContainer: const Color(0xFF2C2C2E),
        outlineVariant: const Color(0xFF38383A),
      );
      final baseTheme = ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        visualDensity: VisualDensity.compact,
      );
      return baseTheme.copyWith(
        textTheme: _macOsTextTheme(baseTheme.textTheme),
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        listTileTheme: const ListTileThemeData(
          dense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xFF262629),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFF38383A), width: 1),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFF2C2C2E),
          selectedColor: const Color(0xFF0A3A66),
          side: const BorderSide(color: Color(0xFF3A3A3C)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      );
    }

    final scheme = ColorScheme.fromSeed(
      seedColor: androidSeedColor,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }
}
