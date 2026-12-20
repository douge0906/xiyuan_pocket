import 'package:flutter/material.dart';

/// 通用偏好，启动时从 StorageService 恢复。
/// 字号缩放作用于全局文字，动效改变过渡时长，触感由原生通道处理。
class UiPrefs {
  UiPrefs._();

  /// 字体缩放：0.85 ~ 2.00。
  ///
  /// 上限从 1.30 提到 2.00：1.30 对低视力用户偏小，而且这个值会与系统
  /// 字号相乘（见 main.dart 的 builder），应用内要给足余量。
  static const double minTextScale = 0.85;
  static const double maxTextScale = 2.00;

  /// 动画时长系数：0（关闭动效）~ 1（完整动效）。
  static const double minMotion = 0.0;
  static const double maxMotion = 1.0;
  static const int motionSteps = 4;
  static int get motionLevel => (motion * motionSteps).round();

  /// 默认 1.1：用户要求「默认字号增加 10%」。
  static double textScale = 1.1;
  static double motion = 1.0;

  /// 全局字体族（空串 = 跟随系统默认）。
  ///
  /// 只收录 Android 系统里**一定存在**的族名，避免用户选到不存在的字体后
  /// 整页回退成默认、以为「设置没生效」。2026-12-08 起默认宋体（serif）。
  static String fontFamily = 'serif';

  /// 可选字体：族名 → 显示名。空串是系统默认（各厂商 ROM 的中文字体）。
  static const List<(String, String)> fontChoices = [
    ('serif', '宋体（衬线）'),
    ('sans-serif', '黑体（无衬线）'),
    ('monospace', '等宽'),
    ('sans-serif-condensed', '紧凑'),
    ('sans-serif-light', '细体'),
    ('', '系统默认'),
  ];

  /// 字号档位：以 18 号为标准锚点，`-_18_+` 每点一下就是 1 号。
  static const int baseFontSize = 18;

  /// 当前档位对应的「字号」数字（用于 `-_18_+` 展示）。
  static int get fontSizeNumber => (baseFontSize * textScale).round();

  /// 按字号数字反推缩放比。
  static double scaleForFontSize(int size) => size / baseFontSize;

  /// 档位也是发送给原生通道的编号。仅有开关的设备只区分零和非零。
  static const List<String> hapticChoices = ['关闭', '弱', '中', '强', '极强'];

  /// 默认「中」。
  static int hapticLevel = 2;

  /// 任一项变化都通知（设置页/通用监听据此重建）。
  static final ValueNotifier<int> notifier = ValueNotifier<int>(0);

  /// 仅字号缩放或字体族变化时通知（供 MaterialApp 根树监听，避免改振动/动效触发整树重建）。
  static final ValueNotifier<int> typographyNotifier = ValueNotifier<int>(0);

  /// 字体缩放对应的 TextScaler（MediaQuery 用）。
  static TextScaler get textScaler => TextScaler.linear(textScale);

  /// 动画强度为 0 时，页面应跳过过渡动画。
  static bool get motionOff => motion <= 0.01;

  /// 按动画强度缩放一个时长（0 强度 → 几乎瞬时）。
  static Duration dur(Duration base) {
    if (motionOff) return const Duration(milliseconds: 1);
    final ms = (base.inMilliseconds * motion).round();
    return Duration(milliseconds: ms < 1 ? 1 : ms);
  }

  /// 当前振动档位文案。
  static String get hapticLabel => hapticChoices[hapticLevel];

  /// 振动是否开启（与 `hapticLevel > 0` 等价）。
  static bool get haptics => hapticLevel > 0;

  static void setTextScale(double v) {
    final c = v.clamp(minTextScale, maxTextScale);
    if ((textScale - c).abs() < 0.001) return;
    textScale = c;
    notifier.value++;
    typographyNotifier.value++;
  }

  static void setHaptics(bool v) {
    setHapticLevel(v ? (hapticLevel == 0 ? 2 : hapticLevel) : 0);
  }

  static void setFontFamily(String v) {
    if (fontFamily == v) return;
    fontFamily = v;
    notifier.value++;
    typographyNotifier.value++;
  }

  /// 按字号数字设置缩放（`-_18_+` 用）。
  static void setFontSizeNumber(int size) {
    final n = size.clamp(12, 36);
    setTextScale(scaleForFontSize(n));
  }

  /// 设置振动档位（0..4）。试震由调用方负责（`Haptics.fire(level)`）。
  static void setHapticLevel(int level) {
    final i = level.clamp(0, hapticChoices.length - 1);
    if (hapticLevel == i) return;
    hapticLevel = i;
    notifier.value++;
  }

  static void setMotion(double v) {
    // 旧版连续值归到最接近的档位，微弱的非零动效保留在「弱」。
    final bounded = v.clamp(minMotion, maxMotion);
    final c = bounded <= 0.01
        ? 0.0
        : (bounded * motionSteps).round().clamp(1, motionSteps) / motionSteps;
    if ((motion - c).abs() < 0.001) return;
    motion = c;
    notifier.value++;
  }
}
