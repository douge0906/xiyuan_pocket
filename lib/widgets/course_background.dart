import 'dart:io';

import 'package:flutter/material.dart';

import '../services/course_storage.dart';
import '../theme/app_theme.dart';

/// 课表和实时预览共用的背景层。
class CourseBackground extends StatelessWidget {
  const CourseBackground({super.key, required this.child, this.fallbackColor});

  final Widget child;
  final Color? fallbackColor;

  static File? get image {
    final path = CourseStorage.backgroundImageCache;
    if (path.isEmpty) return null;
    final file = File(path);
    return file.existsSync() ? file : null;
  }

  static Gradient gradientFor(Color color, double strength, String style) {
    final light =
        Color.alphaBlend(Colors.white.withValues(alpha: strength), color);
    return switch (style) {
      'diagonal' => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, Color.lerp(light, color, .4)!, color],
          stops: const [0, .46, 1],
        ),
      'glow' => RadialGradient(
          center: const Alignment(-.45, -.85),
          radius: 1.32,
          colors: [light, Color.lerp(light, color, .48)!, color],
          stops: const [0, .55, 1],
        ),
      _ => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [light, color],
        ),
    };
  }

  /// 夜间压暗浅色底图，保留选色的色相。只影响绘制，不改课表方案的存储值。
  static Color displayColor(BuildContext context, Color color) {
    if (!context.isDark ||
        context.designStyle.isClassic ||
        color.computeLuminance() < .12) {
      return color;
    }
    return Color.lerp(context.tokens.canvas, color, .20)!;
  }

  @override
  Widget build(BuildContext context) {
    final imageFile = image;
    final argb = CourseStorage.backgroundColorCache;
    final color = argb == null ? null : displayColor(context, Color(argb));
    final strength = CourseStorage.bgGradientStrengthCache;
    final darkBase = color != null && color.computeLuminance() < .22;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? fallbackColor ?? context.surfaceColor,
        gradient: color != null && CourseStorage.bgGradientCache
            ? gradientFor(color, darkBase ? strength * .10 : strength,
                CourseStorage.bgGradientStyleCache)
            : null,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (imageFile != null) ...[
            Positioned.fill(
              child: Image.file(imageFile,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
            Positioned.fill(
              child: ColoredBox(
                color: context.surfaceColor.withValues(
                  alpha: (CourseStorage.backgroundDimCache +
                          (context.isDark ? 0.06 : 0))
                      .clamp(0.0, 0.95),
                ),
              ),
            ),
          ],
          child,
        ],
      ),
    );
  }
}
