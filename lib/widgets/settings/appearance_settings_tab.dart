import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/theme_controller.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class AppearanceSettingsTab extends StatelessWidget {
  const AppearanceSettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final controller = context.watch<ThemeController>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '主题外观',
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '支持浅灰白日间主题与 iPhone OLED 深色主题切换。',
          style: TextStyle(color: p.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: p.bgBase,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.brightness_auto_rounded,
                  label: '跟随系统',
                  selected: controller.themeMode == ThemeMode.system,
                  onTap: () {
                    DshHaptics.selection();
                    controller.setThemeMode(ThemeMode.system);
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.light_mode_rounded,
                  label: '浅色',
                  selected: controller.themeMode == ThemeMode.light,
                  onTap: () {
                    DshHaptics.selection();
                    controller.setThemeMode(ThemeMode.light);
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.dark_mode_rounded,
                  label: '深色',
                  selected: controller.themeMode == ThemeMode.dark,
                  onTap: () {
                    DshHaptics.selection();
                    controller.setThemeMode(ThemeMode.dark);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          '主界面动态光效',
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Gemini 风格多色弥散极光背景与输入流光边框（切后台自动休眠省电）。',
          style: TextStyle(color: p.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        for (final preset in GlowPreset.values) ...[
          _GlowPresetTile(
            preset: preset,
            selected: controller.glowPreset == preset,
            onTap: () {
              DshHaptics.selection();
              controller.setGlowPreset(preset);
            },
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _ThemeModeSegment extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeModeSegment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? p.accent : Colors.transparent,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? p.accent : p.textSecondary,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: selected ? p.accent : p.textSecondary,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlowPresetTile extends StatelessWidget {
  final GlowPreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _GlowPresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.bgBase,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? p.accent : p.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: preset.colors.isEmpty ? p.bgElevated : null,
                gradient: preset.colors.isNotEmpty
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: preset.colors,
                      )
                    : null,
                border: Border.all(color: p.border),
              ),
              child: preset.colors.isEmpty
                  ? Icon(
                      Icons.blur_off_rounded,
                      size: 18,
                      color: p.textSecondary,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preset.label,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preset.subtitle,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (selected)
              Icon(
                Icons.check_circle_rounded,
                color: p.accent,
                size: 20,
              )
            else
              Icon(
                Icons.radio_button_unchecked_rounded,
                color: p.textTertiary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
