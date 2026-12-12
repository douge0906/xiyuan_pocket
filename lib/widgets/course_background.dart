import 'dart:io';

import 'package:flutter/material.dart';

import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'style_chrome.dart';

/// 课表和实时预览共用的背景层。原始颜色和透明度始终保留在设置中。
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

  /// 透明度只合成一次。夜间让浅色纸面保留自身色相，暗色选色仍按原色显示。
  static Color displayColor(BuildContext context, Color color) {
    final canvas = context.scaffoldColor;
    var pigment = color.withValues(alpha: 1);
    if (context.isDark && pigment.computeLuminance() > .10) {
      final hsl = HSLColor.fromColor(pigment);
      final tint =
          hsl.withSaturation(hsl.saturation * .62).withLightness(.24).toColor();
      pigment = Color.lerp(context.tokens.canvas, tint, .78)!;
    }
    return Color.alphaBlend(pigment.withValues(alpha: color.a), canvas);
  }

  /// 日期、时间、周次及透明导航共用同一对比度判断。
  static Color inkFor(Color base) {
    final luminance = base.computeLuminance();
    if (luminance > .32) return const Color(0xFF172435);
    if (luminance < .12) return const Color(0xFFF8FAFC);
    return AppTheme.foregroundOn(base);
  }

  @override
  Widget build(BuildContext context) {
    final imageFile = image;
    final argb = CourseStorage.backgroundColorCache;
    final fallback = fallbackColor ?? context.scaffoldColor;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: argb != null
                ? RepaintBoundary(
                    child: CourseColorCanvas(
                      color: Color(argb),
                      strength: CourseStorage.bgGradientCache
                          ? CourseStorage.bgGradientStrengthCache
                          : 0,
                      style: CourseStorage.bgGradientStyleCache,
                    ),
                  )
                : ColoredBox(
                    color: fallback,
                    child: StyleAtmosphereBackdrop(
                      enabled: imageFile == null,
                      child: const SizedBox.expand(),
                    ),
                  ),
          ),
        ),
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
    );
  }
}

/// 实际课表、缩略图和方案示例共用这张画布，缩略图只改变尺寸。
class CourseColorCanvas extends StatelessWidget {
  const CourseColorCanvas({
    super.key,
    required this.color,
    required this.strength,
    required this.style,
    this.child,
  });

  final Color color;
  final double strength;
  final String style;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final base = CourseBackground.displayColor(context, color);
    return CustomPaint(
      painter: _CourseWash(base, strength.clamp(0.0, 1.0) * color.a, style),
      child: child,
    );
  }
}

class _CourseWash extends CustomPainter {
  const _CourseWash(this.base, this.strength, this.style);

  final Color base;
  final double strength;
  final String style;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (strength == 0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = base);
      return;
    }

    // 先确定文字明暗，再限制高光或阴影，防止中间调的日期和节次失去对比度。
    final luminance = base.computeLuminance();
    final dark = luminance <= .179;
    final hsl = HSLColor.fromColor(base);
    // 饱和蓝、紫等底色即使 HSL 明度相同，偏移色相也可能改变文字对比。
    // 只在接近阈值时收回部分偏色，底色与用户选择保持一致。
    final limit =
        dark ? luminance.clamp(.15, .179) : luminance.clamp(.179, .28);
    Color tone(double lightness, double hueShift) {
      var result = hsl
          .withHue((hsl.hue + hueShift * strength + 360) % 360)
          .withLightness((hsl.lightness + lightness * strength).clamp(0.0, 1.0))
          .toColor();
      for (var i = 0; i < 8; i++) {
        final luma = result.computeLuminance();
        if (dark ? luma <= limit : luma >= limit) return result;
        result = Color.lerp(base, result, .5)!;
      }
      return base;
    }

    final lift = dark
        ? .075 * ((.179 - luminance) / .13).clamp(0.0, 1.0)
        : (1 - hsl.lightness) * .76;
    final shade =
        dark ? .062 : .065 * ((luminance - .179) / .32).clamp(0.0, 1.0);
    final diagonal = style == 'diagonal';
    final glow = style == 'glow';
    final top = tone(lift, -5);
    final lower = tone(-shade, 5);
    final ramp = LinearGradient(
      begin: diagonal ? Alignment.topLeft : Alignment.topCenter,
      end: diagonal ? Alignment.bottomRight : Alignment.bottomCenter,
      colors: [
        glow ? Color.lerp(base, top, .40)! : top,
        Color.lerp(base, top, glow ? .26 : .80)!,
        Color.lerp(base, top, glow ? .07 : .30)!,
        Color.lerp(base, lower, .46)!,
        lower,
      ],
      stops: const [0, .22, .50, .80, 1],
    );

    // 在归一化坐标中画柔光。这样在长屏上光晕会延伸至底栏，
    // 宽扁预览里也不会因半径按短边计算而变成一个小白点。
    const rect = Rect.fromLTWH(0, 0, 1, 1);
    canvas.save();
    canvas.scale(size.width, size.height);
    void layer(Gradient fill) {
      canvas.drawRect(rect, Paint()..shader = fill.createShader(rect));
    }

    layer(ramp);
    if (glow || diagonal) {
      layer(RadialGradient(
        center: glow ? const Alignment(-.56, -.58) : const Alignment(.9, -.72),
        radius: glow ? .82 : .70,
        colors: [
          tone(lift, -12).withValues(alpha: glow ? .96 : .52),
          tone(lift * .85, -9).withValues(alpha: glow ? .54 : .26),
          top.withValues(alpha: 0),
        ],
        stops: const [0, .44, 1],
      ));
    }
    if (glow) {
      final reflected = tone(lift * .65, 18);
      layer(RadialGradient(
        center: const Alignment(.96, .74),
        radius: .76,
        colors: [
          reflected.withValues(alpha: .64),
          reflected.withValues(alpha: 0),
        ],
      ));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CourseWash oldDelegate) =>
      base != oldDelegate.base ||
      strength != oldDelegate.strength ||
      style != oldDelegate.style;
}
