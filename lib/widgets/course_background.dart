import 'dart:io';

import 'package:flutter/material.dart';

import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'style_chrome.dart';
import 'native_atmosphere_cache.dart';

/// 课表和实时预览共用的背景层。原始颜色和透明度始终保留在设置中。
class CourseBackground extends StatelessWidget {
  const CourseBackground({super.key, required this.child, this.fallbackColor});

  final Widget child;
  final Color? fallbackColor;

  static String? _cachedImgPath;
  static int _cachedBgRev = -1;
  static File? _cachedImgFile;

  /// 清空背景图存在性缓存（选图/删图时可显式调用；bgRevision 变更也会自动失效）。
  static void invalidateImageCache() {
    _cachedImgPath = null;
    _cachedBgRev = -1;
    _cachedImgFile = null;
  }

  static File? get image {
    final path = CourseStorage.backgroundImageCache;
    if (path.isEmpty) {
      _cachedImgPath = null;
      _cachedImgFile = null;
      return null;
    }
    final rev = CourseStorage.bgRevision.value;
    if (_cachedImgPath == path && _cachedBgRev == rev) {
      return _cachedImgFile;
    }
    final file = File(path);
    final resolved = file.existsSync() ? file : null;
    _cachedImgPath = path;
    _cachedBgRev = rev;
    _cachedImgFile = resolved;
    return resolved;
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
    return LayoutBuilder(builder: (context, constraints) {
      // 列表项里的课表预览高度无界，不能把整页氛围缓存挂到它上面；
      // 仅整页有界画布才由外层宿主统一承载缓存，局部预览沿用原局部背景。
      final pageAreaBounded =
          constraints.hasBoundedWidth && constraints.hasBoundedHeight;
      final imageFile = image;
      final argb = CourseStorage.backgroundColorCache;
      final fallback = fallbackColor ?? context.scaffoldColor;
      final tokens = context.tokens;
      final defaultNativeBackdrop = pageAreaBounded &&
          argb == null &&
          imageFile == null &&
          tokens.style == AppDesignStyle.native &&
          tokens.hasAtmosphereBackdrop;
      final stack = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: argb != null
                  ? RepaintBoundary(
                      child: CourseColorCanvas(
                        color: Color(argb),
                        endColor: CourseStorage.gradientEndCache == null
                            ? null
                            : Color(CourseStorage.gradientEndCache!),
                        strength: CourseStorage.bgGradientCache
                            ? CourseStorage.bgGradientStrengthCache
                            : 0,
                        style: CourseStorage.bgGradientStyleCache,
                      ),
                    )
                  : defaultNativeBackdrop
                      ? const SizedBox.expand()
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
              child: RepaintBoundary(
                child: Image.file(
                  imageFile,
                  fit: BoxFit.cover,
                  cacheWidth: (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .round()
                      .clamp(360, 2160),
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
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
      if (imageFile != null || tokens.style != AppDesignStyle.native) {
        return stack;
      }
      if (argb != null) {
        // 自定义纯色/渐变底图也是静态背景：让 Native 玻璃/铬卡片采样这张
        // 底图预模糊后的缓存，而不是每张卡片每帧实时 BackdropFilter。
        final source = Color(argb);
        final base = CourseBackground.displayColor(context, source);
        final endCache = CourseStorage.gradientEndCache;
        final end = endCache == null
            ? null
            : CourseBackground.displayColor(context, Color(endCache));
        final rawStrength = CourseStorage.bgGradientCache
            ? CourseStorage.bgGradientStrengthCache
            : 0.0;
        final strength =
            rawStrength.clamp(0.0, 1.0) * (end == null ? source.a : 1.0);
        final styleId = CourseStorage.bgGradientStyleCache;
        if (!pageAreaBounded) return stack;
        return NativeAtmosphereHost(
          enabled: true,
          look: _CourseBackdropLook(
            material: tokens.isNativeChrome
                ? NativeAtmosphereMaterial.chrome
                : NativeAtmosphereMaterial.glass,
            isDark: context.isDark,
            base: base,
            end: end,
            strength: strength,
            style: styleId,
          ),
          child: stack,
        );
      }
      if (defaultNativeBackdrop) {
        return StyleAtmosphereBackdrop(scenic: false, child: stack);
      }
      return stack;
    });
  }
}

/// 课表自定义底色/渐变的值语义 Look；与底图渲染参数一一对应。
final class _CourseBackdropLook extends NativeAtmosphereLook {
  const _CourseBackdropLook({
    required this.material,
    required this.isDark,
    required this.base,
    required this.end,
    required this.strength,
    required this.style,
  });

  @override
  final NativeAtmosphereMaterial material;
  @override
  final bool isDark;
  @override
  bool get scenic => false;
  final Color base;
  final Color? end;
  final double strength;
  final String style;

  @override
  CustomPainter createPainter() => _CourseWash(base, strength, style, end);

  @override
  bool operator ==(Object other) =>
      other is _CourseBackdropLook &&
      other.material == material &&
      other.isDark == isDark &&
      other.base == base &&
      other.end == end &&
      other.strength == strength &&
      other.style == style;

  @override
  int get hashCode => Object.hash(material, isDark, base, end, strength, style);
}

/// 实际课表、缩略图和方案示例共用这张画布，缩略图只改变尺寸。
class CourseColorCanvas extends StatelessWidget {
  const CourseColorCanvas({
    super.key,
    required this.color,
    this.endColor,
    required this.strength,
    required this.style,
    this.child,
  });

  final Color color;
  final Color? endColor;
  final double strength;
  final String style;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final base = CourseBackground.displayColor(context, color);
    final last = endColor;
    final end =
        last == null ? null : CourseBackground.displayColor(context, last);
    return CustomPaint(
      painter: _CourseWash(base,
          strength.clamp(0.0, 1.0) * (end == null ? color.a : 1.0), style, end),
      child: child,
    );
  }
}

class _CourseWash extends CustomPainter {
  const _CourseWash(this.base, this.strength, this.style, this.end);
  final Color? end;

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

    if (end != null) {
      _paintPair(canvas, size, end!);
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

  /// 两个色标都是实际选色。仅在中途会跨越文字明暗阈值时收窄明度范围。
  void _paintPair(Canvas canvas, Size size, Color last) {
    final ink = CourseBackground.inkFor(base);
    final lightInk = ink.computeLuminance() > .5;
    final threshold = lightInk
        ? (ink.computeLuminance() + .05) / 4.55 - .05
        : (ink.computeLuminance() + .05) * 4.55 - .05;
    Color stop(double f) {
      final c = Color.lerp(base, last, f * strength)!;
      bool readable(Color color) => lightInk
          ? color.computeLuminance() <= threshold
          : color.computeLuminance() >= threshold;
      if (readable(c)) return c;
      var low = 0.0, high = 1.0;
      for (var i = 0; i < 9; i++) {
        final mid = (low + high) / 2;
        if (readable(Color.lerp(base, c, mid)!)) {
          low = mid;
        } else {
          high = mid;
        }
      }
      return Color.lerp(base, c, low)!;
    }

    final colors = List.generate(9, (i) => stop(i / 8));
    final Gradient ramp = style == 'glow'
        ? RadialGradient(
            center: const Alignment(-.57, -.67), radius: 1.06, colors: colors)
        : LinearGradient(
            begin:
                style == 'diagonal' ? Alignment.topLeft : Alignment.topCenter,
            end: style == 'diagonal'
                ? Alignment.bottomRight
                : Alignment.bottomCenter,
            colors: colors);
    const rect = Rect.fromLTWH(0, 0, 1, 1);
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.drawRect(rect, Paint()..shader = ramp.createShader(rect));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CourseWash oldDelegate) =>
      base != oldDelegate.base ||
      end != oldDelegate.end ||
      strength != oldDelegate.strength ||
      style != oldDelegate.style;
}
