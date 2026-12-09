import 'package:flutter/material.dart';

const ink = Color(0xff162839);
const paper = Color(0xfff7f8fa);
const teal = Color(0xff08695c);
const alarm = Color(0xffbb2c3a);
const softTeal = Color(0xffe0f1ed);
const muted = Color(0xff516574);

ThemeData buildAppTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: teal,
    primary: teal,
    secondary: ink,
    surface: Colors.white,
    error: alarm,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: paper,
    appBarTheme: const AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      centerTitle: false,
    ),
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        color: ink,
        letterSpacing: -1,
      ),
      titleLarge: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleMedium: TextStyle(fontWeight: FontWeight.w700, color: ink),
      bodyMedium: TextStyle(color: ink, height: 1.4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xffe5eaee)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: softTeal,
    ),
  );
}
