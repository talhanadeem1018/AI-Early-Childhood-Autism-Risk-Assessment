import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Calming medical & child-development palette
  static const Color primaryTeal = Color(0xFF2E868A);
  static const Color deepTeal = Color(0xFF1F5461);
  static const Color softBlue = Color(0xFF4F8CC9);
  static const Color gentlePurple = Color(0xFF7B6AA8);
  static const Color mintSurface = Color(0xFFEAF5F4);
  static const Color background = Color(0xFFF4F8FA);
  static const Color cardSurface = Colors.white;
  static const Color textPrimary = Color(0xFF1E363D);
  static const Color textMuted = Color(0xFF5C747A);
  static const Color borderLight = Color(0xFFDCE8EA);

  static const Color lowColor = Color(0xFF2E7D5E);
  static const Color moderateColor = Color(0xFFC27A21);
  static const Color highColor = Color(0xFFB84545);

  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryTeal,
      primary: primaryTeal,
      secondary: softBlue,
      tertiary: gentlePurple,
      surface: cardSurface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: deepTeal,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: deepTeal,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: borderLight),
        ),
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: deepTeal,
          fontWeight: FontWeight.w800,
          fontSize: 22,
        ),
        titleMedium: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
        bodyMedium: TextStyle(
          color: textPrimary,
          fontSize: 14,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          color: textMuted,
          fontSize: 13,
          height: 1.45,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryTeal,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: deepTeal,
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: borderLight, width: 1.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primaryTeal, width: 1.8),
        ),
      ),
    );
  }
}
