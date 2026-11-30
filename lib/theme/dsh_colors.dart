import 'package:flutter/material.dart';

class DshColors {
  // 背景色（1:1 DeepSeek Harness 浅灰白极简桌面主题基准常量）
  static const Color bgBase = Color(0xFFFFFFFF);
  static const Color bgSidebar = Color(0xFFF7F8FA);
  static const Color bgSurface = Color(0xFFFFFFFF);
  static const Color bgElevated = Color(0xFFF3F4F6);
  static const Color bgHover = Color(0xFFECEEF2);

  // 文本色
  static const Color textPrimary = Color(0xFF181A1F);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color textTertiary = Color(0xFF9CA3AF);

  // 品牌与强调色
  static const Color accent = Color(0xFF4D6BFE);
  static const Color accentPrimary = Color(0xFF4D6BFE);
  static const Color accentSecondary = Color(0xFF3B5BFD);
  static const Color accentSoft = Color(0xFFEBF2FF);
  static const Color accentDisabled = Color(0xFFB4C6FC);

  // 深度模式 & 星标色
  static const Color deepOrange = Color(0xFFEA580C);
  static const Color deepOrangeBorder = Color(0xFFF59E0B);
  static const Color deepOrangeSoft = Color(0xFFFFF7ED);
  static const Color starGold = Color(0xFFF59E0B);

  // 状态色
  static const Color toolRunning = Color(0xFFF59E0B);
  static const Color toolSuccess = Color(0xFF16A34A);
  static const Color toolError = Color(0xFFEF4444);
  static const Color toolWarning = Color(0xFFEA580C);

  // 边框色
  static const Color border = Color(0xFFE5E7EB);
  static const Color borderDefault = Color(0xFFE5E7EB);
  static const Color borderLight = Color(0xFFF0F1F4);
}

@immutable
class DshPalette extends ThemeExtension<DshPalette> {
  final Color bgBase;
  final Color bgSidebar;
  final Color bgSurface;
  final Color bgElevated;
  final Color bgHover;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color accentDisabled;
  final Color deepOrangeSoft;
  final Color border;
  final Color borderLight;
  final bool isDark;

  const DshPalette({
    required this.bgBase,
    required this.bgSidebar,
    required this.bgSurface,
    required this.bgElevated,
    required this.bgHover,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.accentDisabled,
    required this.deepOrangeSoft,
    required this.border,
    required this.borderLight,
    required this.isDark,
  });

  static const DshPalette light = DshPalette(
    bgBase: DshColors.bgBase,
    bgSidebar: DshColors.bgSidebar,
    bgSurface: DshColors.bgSurface,
    bgElevated: DshColors.bgElevated,
    bgHover: DshColors.bgHover,
    textPrimary: DshColors.textPrimary,
    textSecondary: DshColors.textSecondary,
    textTertiary: DshColors.textTertiary,
    accent: DshColors.accent,
    accentSoft: DshColors.accentSoft,
    accentDisabled: DshColors.accentDisabled,
    deepOrangeSoft: DshColors.deepOrangeSoft,
    border: DshColors.border,
    borderLight: DshColors.borderLight,
    isDark: false,
  );

  static const DshPalette dark = DshPalette(
    bgBase: Color(0xFF0B0D12),
    bgSidebar: Color(0xFF11141C),
    bgSurface: Color(0xFF151922),
    bgElevated: Color(0xFF1D2330),
    bgHover: Color(0xFF252D3D),
    textPrimary: Color(0xFFF3F5F9),
    textSecondary: Color(0xFFA0A8B8),
    textTertiary: Color(0xFF6B7280),
    accent: Color(0xFF6482FF),
    accentSoft: Color(0xFF1A2547),
    accentDisabled: Color(0xFF33447A),
    deepOrangeSoft: Color(0xFF2D1C12),
    border: Color(0xFF273042),
    borderLight: Color(0xFF1C2230),
    isDark: true,
  );

  @override
  DshPalette copyWith({
    Color? bgBase,
    Color? bgSidebar,
    Color? bgSurface,
    Color? bgElevated,
    Color? bgHover,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentSoft,
    Color? accentDisabled,
    Color? deepOrangeSoft,
    Color? border,
    Color? borderLight,
    bool? isDark,
  }) {
    return DshPalette(
      bgBase: bgBase ?? this.bgBase,
      bgSidebar: bgSidebar ?? this.bgSidebar,
      bgSurface: bgSurface ?? this.bgSurface,
      bgElevated: bgElevated ?? this.bgElevated,
      bgHover: bgHover ?? this.bgHover,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      accentDisabled: accentDisabled ?? this.accentDisabled,
      deepOrangeSoft: deepOrangeSoft ?? this.deepOrangeSoft,
      border: border ?? this.border,
      borderLight: borderLight ?? this.borderLight,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  DshPalette lerp(ThemeExtension<DshPalette>? other, double t) {
    if (other is! DshPalette) return this;
    return DshPalette(
      bgBase: Color.lerp(bgBase, other.bgBase, t) ?? bgBase,
      bgSidebar: Color.lerp(bgSidebar, other.bgSidebar, t) ?? bgSidebar,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t) ?? bgSurface,
      bgElevated: Color.lerp(bgElevated, other.bgElevated, t) ?? bgElevated,
      bgHover: Color.lerp(bgHover, other.bgHover, t) ?? bgHover,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textTertiary:
          Color.lerp(textTertiary, other.textTertiary, t) ?? textTertiary,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      accentDisabled:
          Color.lerp(accentDisabled, other.accentDisabled, t) ?? accentDisabled,
      deepOrangeSoft:
          Color.lerp(deepOrangeSoft, other.deepOrangeSoft, t) ?? deepOrangeSoft,
      border: Color.lerp(border, other.border, t) ?? border,
      borderLight: Color.lerp(borderLight, other.borderLight, t) ?? borderLight,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension DshPaletteContext on BuildContext {
  DshPalette get dsh =>
      Theme.of(this).extension<DshPalette>() ?? DshPalette.light;
}
