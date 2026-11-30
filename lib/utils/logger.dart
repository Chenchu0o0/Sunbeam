class DshLogger {
  static void info(String message) => print('[INFO] $message');
  static void error(String message, [Object? error]) {
    print('[ERROR] $message');
    if (error != null) print('  → $error');
  }
  static void debug(String message) => print('[DEBUG] $message');
}
