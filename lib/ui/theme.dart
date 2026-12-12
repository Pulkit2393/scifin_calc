import 'package:flutter/material.dart';

/// Themes: Matte Dark / Crisp Daylight (CALC_PRO_SPEC.md §1.1).
/// System fonts only — zero external font fetches.

const Color kShiftGold = Color(0xFFC9A227);
const Color kModeBlue = Color(0xFF2F6FDE);
const Color kDangerRed = Color(0xFF8E2F2F);

ThemeData buildMatteDark() {
  const scheme = ColorScheme.dark(
    primary: kShiftGold,
    secondary: kModeBlue,
    surface: Color(0xFF17181C),
    onSurface: Color(0xFFE8E9EC),
    error: Color(0xFFE57373),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF101115),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF17181C),
      foregroundColor: Color(0xFFE8E9EC),
      elevation: 0,
    ),
    cardColor: const Color(0xFF1D1F24),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      filled: true,
      fillColor: Color(0xFF23252B),
    ),
  );
}

ThemeData buildCrispDaylight() {
  const scheme = ColorScheme.light(
    primary: Color(0xFF8A6D00),
    secondary: kModeBlue,
    surface: Colors.white,
    onSurface: Color(0xFF17181C),
    error: Color(0xFFB3261E),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFF2F3F5),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Color(0xFF17181C),
      elevation: 0,
    ),
    cardColor: Colors.white,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      filled: true,
      fillColor: Color(0xFFF7F8FA),
    ),
  );
}
