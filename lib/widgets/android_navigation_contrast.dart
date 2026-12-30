import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// 部分 Android 桌面按系统明暗绘制三键，即使窗口已指定相反的图标颜色。
/// 经典及其轻盈紫试用仅接管底部按键区，不改变状态栏或页面的安全区。
class AndroidNavigationContrast extends StatelessWidget {
  const AndroidNavigationContrast({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final android = theme.platform == TargetPlatform.android;
    final t = context.tokens;
    final system = MediaQuery.platformBrightnessOf(context);
    // 常规三键栏约 48 dp，手势条更薄。键盘弹出时 padding.bottom 为 0。
    final buttons = android && t.style.isClassic && bottom >= 40;
    final separate = theme.brightness != system;
    final canvas = theme.scaffoldBackgroundColor;
    final color = separate ? Color.lerp(canvas, t.ink, .8)! : canvas;

    // 子树结构保持固定，切试用或换系统导航模式时保留当前路由和输入。
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (buttons)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bottom,
            child: IgnorePointer(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  systemNavigationBarColor: color,
                  systemNavigationBarIconBrightness: system == Brightness.dark
                      ? Brightness.light
                      : Brightness.dark,
                ),
                child: separate
                    ? ColoredBox(color: color)
                    : const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }
}
