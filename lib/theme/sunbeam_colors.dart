import 'package:flutter/material.dart';

class SunbeamColors {
  // 苹果原生语义色（仅用于状态指示与警示，杜绝大面积黄/棕/粉）
  static const Color onlineGreen = Color(0xFF34C759);
  static const Color warningAmber = Color(0xFFFF9F0A);
  static const Color dangerRed = Color(0xFFFF3B30);

  // 兼容别名
  static const Color emerald = onlineGreen;
  static const Color amber = warningAmber;
  static const Color danger = dangerRed;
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
  final Color accentForeground;
  final Color accentSoft;
  final Color border;
  final Color borderLight;
  final Color glassFill;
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
    required this.accentForeground,
    required this.accentSoft,
    required this.border,
    required this.borderLight,
    required this.glassFill,
    required this.isDark,
  });

  static const SunbeamPalette light = SunbeamPalette(
    bgBase: Color(0xFFF2F2F7),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFE5E5EA),
    bgHover: Color(0xFFD1D1D6),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF6C6C70),
    textTertiary: Color(0xFFAEAEB2),
    accent: Color(0xFF000000),
    accentForeground: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE5E5EA),
    border: Color(0xFFD1D1D6),
    borderLight: Color(0xFFE5E5EA),
    glassFill: Color(0xCCF7F7F7),
    isDark: false,
  );

  static const SunbeamPalette dark = SunbeamPalette(
    bgBase: Color(0xFF000000),
    bgSurface: Color(0xFF1C1C1E),
    bgElevated: Color(0xFF2C2C2E),
    bgHover: Color(0xFF3A3A3C),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF98989F),
    textTertiary: Color(0xFF636366),
    accent: Color(0xFFFFFFFF),
    accentForeground: Color(0xFF000000),
    accentSoft: Color(0xFF2C2C2E),
    border: Color(0xFF38383A),
    borderLight: Color(0xFF2C2C2E),
    glassFill: Color(0xCC1C1C1E),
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
    Color? accentForeground,
    Color? accentSoft,
    Color? border,
    Color? borderLight,
    Color? glassFill,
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
      accentForeground: accentForeground ?? this.accentForeground,
      accentSoft: accentSoft ?? this.accentSoft,
      border: border ?? this.border,
      borderLight: borderLight ?? this.borderLight,
      glassFill: glassFill ?? this.glassFill,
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
      accentForeground:
          Color.lerp(accentForeground, other.accentForeground, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderLight: Color.lerp(borderLight, other.borderLight, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension SunbeamContextExt on BuildContext {
  SunbeamPalette get sb =>
      Theme.of(this).extension<SunbeamPalette>() ?? SunbeamPalette.light;
}
