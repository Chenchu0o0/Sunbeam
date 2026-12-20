import 'package:flutter/material.dart';

class SunbeamColors {
  static const Color amber = Color(0xFFF59E0B);
  static const Color gold = Color(0xFFFBBF24);
  static const Color orange = Color(0xFFF97316);
  static const Color emerald = Color(0xFF10B981);
  static const Color sky = Color(0xFF38BDF8);
  static const Color danger = Color(0xFFEF4444);
}

@immutable
class SunbeamPalette extends ThemeExtension<SunbeamPalette> {
  final Color bgBase;
  final Color bgSurface;
  final Color bgElevated;
  final Color bgHover;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color border;
  final Color borderLight;
  final bool isDark;

  const SunbeamPalette({
    required this.bgBase,
    required this.bgSurface,
    required this.bgElevated,
    required this.bgHover,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.border,
    required this.borderLight,
    required this.isDark,
  });

  static const SunbeamPalette light = SunbeamPalette(
    bgBase: Color(0xFFF6F7F9),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFECEEF2),
    bgHover: Color(0xFFE2E5EB),
    textPrimary: Color(0xFF111318),
    textSecondary: Color(0xFF5A6270),
    textTertiary: Color(0xFF8C94A3),
    accent: Color(0xFFD97706),
    accentSoft: Color(0xFFFEF3C7),
    border: Color(0xFFDDE1E7),
    borderLight: Color(0xFFECEEF2),
    isDark: false,
  );

  static const SunbeamPalette dark = SunbeamPalette(
    bgBase: Color(0xFF0A0C10),
    bgSurface: Color(0xFF12161E),
    bgElevated: Color(0xFF1A202C),
    bgHover: Color(0xFF232B3B),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF9CA3AF),
    textTertiary: Color(0xFF6B7280),
    accent: Color(0xFFF59E0B),
    accentSoft: Color(0xFF2B2111),
    border: Color(0xFF252C3B),
    borderLight: Color(0xFF1C222E),
    isDark: true,
  );

  @override
  SunbeamPalette copyWith({
    Color? bgBase,
    Color? bgSurface,
    Color? bgElevated,
    Color? bgHover,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentSoft,
    Color? border,
    Color? borderLight,
    bool? isDark,
  }) {
    return SunbeamPalette(
      bgBase: bgBase ?? this.bgBase,
      bgSurface: bgSurface ?? this.bgSurface,
      bgElevated: bgElevated ?? this.bgElevated,
      bgHover: bgHover ?? this.bgHover,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      border: border ?? this.border,
      borderLight: borderLight ?? this.borderLight,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  SunbeamPalette lerp(ThemeExtension<SunbeamPalette>? other, double t) {
    if (other is! SunbeamPalette) return this;
    return SunbeamPalette(
      bgBase: Color.lerp(bgBase, other.bgBase, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgElevated: Color.lerp(bgElevated, other.bgElevated, t)!,
      bgHover: Color.lerp(bgHover, other.bgHover, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderLight: Color.lerp(borderLight, other.borderLight, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension SunbeamContextExt on BuildContext {
  SunbeamPalette get sb =>
      Theme.of(this).extension<SunbeamPalette>() ?? SunbeamPalette.dark;
}
