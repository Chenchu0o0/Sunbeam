import 'dart:async';
import 'package:flutter/services.dart';

/// 轻量封装 iOS Taptic Engine / 触觉反馈，统一各交互层级手感。
abstract final class DshHaptics {
  static void selection() => unawaited(HapticFeedback.selectionClick());

  static void light() => unawaited(HapticFeedback.lightImpact());

  static void medium() => unawaited(HapticFeedback.mediumImpact());
}
