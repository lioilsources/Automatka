import 'package:flutter/material.dart';

const _seedColor = Color(0xFF1B6CA8);

ThemeData _base(ColorScheme colorScheme) => ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      cardTheme: CardThemeData(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        filled: true,
      ),
    );

final appTheme = _base(
  ColorScheme.fromSeed(seedColor: _seedColor, brightness: Brightness.light),
);

final appDarkTheme = _base(
  ColorScheme.fromSeed(seedColor: _seedColor, brightness: Brightness.dark),
);

/// Dětský režim: velké prvky, vysoký kontrast.
const kidButtonHeight = 120.0;
const kidButtonTextStyle = TextStyle(fontSize: 32, fontWeight: FontWeight.bold);
const kidArrivedColor = Color(0xFF1E7B34);
const kidLeaveColor = Color(0xFF0B4F8A);
const kidSosColor = Color(0xFFB3261E);
