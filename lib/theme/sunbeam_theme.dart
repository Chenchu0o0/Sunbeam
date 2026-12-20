import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'sunbeam_colors.dart';

class SunbeamTheme {
  static ThemeData get lightTheme => _build(SunbeamPalette.light);
  static ThemeData get darkTheme => _build(SunbeamPalette.dark);

  static ThemeData _build(SunbeamPalette p) {
    final colorScheme = p.isDark
        ? ColorScheme.dark(
            primary: p.accent,
            onPrimary: p.accentForeground,
            secondary: p.textSecondary,
            onSecondary: p.bgBase,
            surface: p.bgSurface,
            onSurface: p.textPrimary,
            error: SunbeamColors.dangerRed,
            onError: Colors.white,
            outline: p.border,
          )
        : ColorScheme.light(
            primary: p.accent,
            onPrimary: p.accentForeground,
            secondary: p.textSecondary,
            onSecondary: p.bgBase,
            surface: p.bgSurface,
            onSurface: p.textPrimary,
            error: SunbeamColors.dangerRed,
            onError: Colors.white,
            outline: p.border,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: p.isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.bgBase,
      colorScheme: colorScheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: p.bgHover.withValues(alpha: 0.35),
      hoverColor: Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: p.isDark ? Brightness.dark : Brightness.light,
        primaryColor: p.accent,
        scaffoldBackgroundColor: p.bgBase,
        barBackgroundColor: p.glassFill,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bgSurface,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.borderLight,
        thickness: 0.5,
        space: 0.5,
      ),
      cardTheme: CardThemeData(
        color: p.bgSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.accentForeground,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.border, width: 0.8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.textPrimary,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.bgElevated,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border, width: 1.0),
        ),
        hintStyle: TextStyle(color: p.textTertiary, fontSize: 14),
        labelStyle: TextStyle(color: p.textSecondary, fontSize: 13),
      ),
      extensions: [p],
    );
  }
}
