import 'package:flutter/foundation.dart';

class DshLogger {
  static void info(String message) => debugPrint('[INFO] $message');
  static void error(String message, [Object? error]) {
    debugPrint('[ERROR] $message');
    if (error != null) debugPrint('  → $error');
  }
  static void debug(String message) => debugPrint('[DEBUG] $message');
}
