import 'package:flutter/material.dart';

class SunbeamColors {
  // Sharkode 原版暖纸漆黑核心常量 + iOS 原生语义色
  static const Color paper = Color(0xFFF8F7F3);
  static const Color ink = Color(0xFF1B1B1B);
  static const Color lacquer = Color(0xFF0A0A0A);
  static const Color cancelRed = Color(0xFF61171F);
  static const Color focusSage = Color(0xFF4F594F);

  static const Color onlineGreen = Color(0xFF34C759);
  static const Color warningAmber = Color(0xFFFF9F0A);
  static const Color dangerRed = Color(0xFFCC332E);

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
  final Color pillFill;
  final Color pillStroke;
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
    required this.pillFill,
    required this.pillStroke,
    required this.isDark,
  });

  /// Sharkode 原版暖纸 + 漆黑主题（默认）
  static const SunbeamPalette light = SunbeamPalette(
    bgBase: Color(0xFFF8F7F3),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFEFEEE8),
    bgHover: Color(0xFFE4E2DA),
    textPrimary: Color(0xFF1B1B1B),
    textSecondary: Color(0xFF6E6D68),
    textTertiary: Color(0xFF9E9C96),
    accent: Color(0xFF0A0A0A),
    accentForeground: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEBEAE4),
    border: Color(0x2E1B1B1B), // #1B1B1B @ 18%
    borderLight: Color(0x161B1B1B),
    glassFill: Color(0xE0F8F7F3),
    pillFill: Color(0x0C000000), // #000 @ ~4.7%
    pillStroke: Color(0x2E1B1B1B), // #1B1B1B @ 18%
    isDark: false,
  );

  /// 可选深色主题
  static const SunbeamPalette dark = SunbeamPalette(
    bgBase: Color(0xFF0A0A0C),
    bgSurface: Color(0xFF1C1C1E),
    bgElevated: Color(0xFF2C2C2E),
    bgHover: Color(0xFF3A3A3C),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFF98989F),
    textTertiary: Color(0xFF636366),
    accent: Color(0xFFFFFFFF),
    accentForeground: Color(0xFF0A0A0A),
    accentSoft: Color(0xFF2C2C2E),
    border: Color(0xFF38383A),
    borderLight: Color(0xFF2C2C2E),
    glassFill: Color(0xD81C1C1E),
    pillFill: Color(0x18FFFFFF),
    pillStroke: Color(0x33FFFFFF),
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
    Color? pillFill,
    Color? pillStroke,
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
      pillFill: pillFill ?? this.pillFill,
      pillStroke: pillStroke ?? this.pillStroke,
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
      pillFill: Color.lerp(pillFill, other.pillFill, t)!,
      pillStroke: Color.lerp(pillStroke, other.pillStroke, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension SunbeamContextExt on BuildContext {
  SunbeamPalette get sb =>
      Theme.of(this).extension<SunbeamPalette>() ?? SunbeamPalette.light;
}
