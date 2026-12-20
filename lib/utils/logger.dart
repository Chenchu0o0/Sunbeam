import 'package:flutter/foundation.dart';

class SunbeamLogger {
  static void info(String message) => debugPrint('[Sunbeam][INFO] $message');
  static void error(String message, [Object? error]) {
    debugPrint('[Sunbeam][ERROR] $message');
    if (error != null) debugPrint('  → $error');
  }
  static void debug(String message) => debugPrint('[Sunbeam][DEBUG] $message');
}
