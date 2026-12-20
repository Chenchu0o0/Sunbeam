import 'package:flutter/material.dart';
import 'secret_store.dart';

class ThemeController extends ChangeNotifier {
  static final ThemeController _instance = ThemeController._internal();
  static const String _themeModeKey = 'sunbeam.v1.theme_mode';

  SecretStore _store = KeychainSecretStore();
  ThemeMode _themeMode = ThemeMode.light;

  ThemeController._internal();

  static ThemeController get instance => _instance;

  ThemeMode get themeMode => _themeMode;

  Future<void> initialize({SecretStore? secretStore}) async {
    if (secretStore != null) {
      _store = secretStore;
    }
    final rawMode = await _store.read(_themeModeKey);
    _themeMode = switch (rawMode) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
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
}
