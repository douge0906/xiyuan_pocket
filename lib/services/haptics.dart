import 'dart:async';

import 'package:flutter/services.dart';

import 'ui_prefs.dart';

enum HapticCapability { unavailable, binary, graded }

/// 仅在设备明确支持调整振幅时提供分级触感，其他平台使用开关。
class Haptics {
  Haptics._();

  static const MethodChannel _channel = MethodChannel('xiyuan/haptics');

  static Future<HapticCapability> capability() async {
    try {
      final result = await _channel
          .invokeMethod<String>('capability')
          .timeout(const Duration(seconds: 1));
      _retryAfterMs = 0;
      return switch (result) {
        'graded' => HapticCapability.graded,
        'unavailable' => HapticCapability.unavailable,
        _ => HapticCapability.binary,
      };
    } catch (_) {
      return HapticCapability.binary;
    }
  }

  static int _retryAfterMs = 0;
  static int _lastAtMs = 0;
  static int _lastLevel = 0;

  static void tap() => fire(UiPrefs.hapticLevel);

  /// 试震与全局指针监听会收到同一次点击。只合并同档的重复调用，
  /// 快速切换到其他档位时仍需让用户感受到新强度。
  static void fire(int level) {
    if (level <= 0) {
      _lastLevel = 0;
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    level = level.clamp(1, UiPrefs.hapticChoices.length - 1);
    if (level == _lastLevel && now - _lastAtMs < 80) return;
    _lastAtMs = now;
    _lastLevel = level;
    unawaited(_invoke(level));
  }

  static Future<void> _invoke(int level) async {
    if (DateTime.now().millisecondsSinceEpoch >= _retryAfterMs) {
      try {
        await _channel.invokeMethod<bool>('tap', {'level': level});
        return;
      } on MissingPluginException {
        // 未接通道的平台走系统触感，避免每次点击都抛异常。
        _retryAfterMs = DateTime.now().millisecondsSinceEpoch + 30000;
      } catch (_) {
        // 原生服务暂不可用，尝试系统触感。
      }
    }
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {
      // 无触感反馈不应影响点击本身。
    }
  }
}
