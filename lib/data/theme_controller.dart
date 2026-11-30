import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'secret_store.dart';

enum GlowPreset {
  starlight(
    id: 'starlight',
    label: '星海流光',
    subtitle: '钴蓝 · 极光紫 · 冰青（默认）',
    colors: [Color(0xFF4D6BFE), Color(0xFF8B5CF6), Color(0xFF06B6D4)],
  ),
  sunlit(
    id: 'sunlit',
    label: '晨曦暖阳',
    subtitle: '琥珀金 · 珊瑚粉 · 霞紫',
    colors: [Color(0xFFF59E0B), Color(0xFFFB7185), Color(0xFFA855F7)],
  ),
  aurora(
    id: 'aurora',
    label: '幻彩极光',
    subtitle: '天青 · 靛蓝 · 玫红 · 暖橙',
    colors: [
      Color(0xFF38BDF8),
      Color(0xFF6366F1),
      Color(0xFFEC4899),
      Color(0xFFF97316),
    ],
  ),
  crimson(
    id: 'crimson',
    label: '绯红星云',
    subtitle: '玫瑰红 · 炽橙 · 紫罗兰',
    colors: [Color(0xFFF43F5E), Color(0xFFF97316), Color(0xFF9333EA)],
  ),
  off(
    id: 'off',
    label: '极简无光效',
    subtitle: '关闭背景流光与输入边框光环，更省电',
    colors: [],
  );

  final String id;
  final String label;
  final String subtitle;
  final List<Color> colors;

  const GlowPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.colors,
  });

  static GlowPreset fromId(String? raw) {
    for (final preset in GlowPreset.values) {
      if (preset.id == raw) return preset;
    }
    return GlowPreset.starlight;
  }
}

class ThemeController extends ChangeNotifier {
  static final ThemeController _instance = ThemeController._internal();
  static const String _themeModeKey = 'dsh_sunlit.v1.theme_mode';
  static const String _glowPresetKey = 'dsh_sunlit.v1.glow_preset';

  SecretStore _store = KeychainSecretStore();
  ThemeMode _themeMode = ThemeMode.system;
  GlowPreset _glowPreset = GlowPreset.starlight;

  ThemeController._internal();

  static ThemeController get instance => _instance;

  ThemeMode get themeMode => _themeMode;
  GlowPreset get glowPreset => _glowPreset;
  bool get glowEnabled =>
      _glowPreset != GlowPreset.off && _glowPreset.colors.isNotEmpty;

  Future<void> initialize({SecretStore? secretStore}) async {
    if (secretStore != null) {
      _store = secretStore;
    }
    final rawMode = await _store.read(_themeModeKey);
    final rawGlow = await _store.read(_glowPresetKey);
    _themeMode = switch (rawMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    _glowPreset = GlowPreset.fromId(rawGlow);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final encoded = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _store.write(_themeModeKey, encoded);
  }

  Future<void> setGlowPreset(GlowPreset preset) async {
    if (_glowPreset == preset) return;
    _glowPreset = preset;
    notifyListeners();
    await _store.write(_glowPresetKey, preset.id);
  }
}
