import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';
import 'pressable.dart';

/// Even Keel 专属「扎染拼接（Tie-Dye Patchwork）」色板与配色组合。
///
/// 兼具「柔光粉彩晕染」与「鲜艳高反差撞色」两种情绪，通过斜切拼接布块、
/// 同心绞缬（Shibori）水彩晕圈与精致拼布虚线缝线，在全 App 所有页面形成
/// 统一且极具辨识度的手工扎染美学。
class TieDyePalette {
  TieDyePalette._();

  // ---- 鲜艳扎染主色（高反差撞色） ----
  static const Color indigo = Color(0xFF5B3DFF);
  static const Color magenta = Color(0xFFFF2E88);
  static const Color tangerine = Color(0xFFFF7324);
  static const Color cerulean = Color(0xFF00B8FF);
  static const Color lime = Color(0xFF9BE62B);
  static const Color mint = Color(0xFF0EDB94);
  static const Color marigold = Color(0xFFFFBE1A);
  static const Color violet = Color(0xFF9B4DFF);
  static const Color deepIndigo = Color(0xFF171033);

  // ---- 柔和织物底染（浅色透气区） ----
  static const Color creamCloth = Color(0xFFFDF8F0);
  static const Color blushWash = Color(0xFFFFE1F0);
  static const Color skyWash = Color(0xFFD8F3FF);
  static const Color butterWash = Color(0xFFFFF1C7);
  static const Color lilacWash = Color(0xFFEAE2FF);
  static const Color mintWash = Color(0xFFD6FAED);
  static const Color peachWash = Color(0xFFFFE5D3);

  /// 6 组手工扎染拼接配色方案（交替融合柔和与撞色）。
  static const List<TieDyeSwatch> swatches = [
    // 0: 电光靛紫 × 蜜桃橘 × 丁香底
    TieDyeSwatch(
      softBase: Color(0xFFFDF8FF),
      washA: lilacWash,
      washB: peachWash,
      boldPrimary: indigo,
      boldAccent: magenta,
      counterBloom: tangerine,
      darkBase: Color(0xFF1A1434),
      spliceAngle: 0,
    ),
    // 1: 孔雀松石蓝 × 酸青薄荷 × 冰蓝底
    TieDyeSwatch(
      softBase: Color(0xFFF5FCFF),
      washA: skyWash,
      washB: mintWash,
      boldPrimary: cerulean,
      boldAccent: mint,
      counterBloom: lime,
      darkBase: Color(0xFF102033),
      spliceAngle: 1,
    ),
    // 2: 莓果品红 × 金盏暖黄 × 浅樱底
    TieDyeSwatch(
      softBase: Color(0xFFFFF8FB),
      washA: blushWash,
      washB: butterWash,
      boldPrimary: magenta,
      boldAccent: marigold,
      counterBloom: violet,
      darkBase: Color(0xFF281228),
      spliceAngle: 2,
    ),
    // 3: 暖阳橘橙 × 电光蓝紫 × 蜜桃底
    TieDyeSwatch(
      softBase: Color(0xFFFFFAF4),
      washA: peachWash,
      washB: skyWash,
      boldPrimary: tangerine,
      boldAccent: indigo,
      counterBloom: cerulean,
      darkBase: Color(0xFF271817),
      spliceAngle: 3,
    ),
    // 4: 薄荷翠绿 × 丁香紫 × 奶油底
    TieDyeSwatch(
      softBase: Color(0xFFF5FFF9),
      washA: mintWash,
      washB: lilacWash,
      boldPrimary: mint,
      boldAccent: violet,
      counterBloom: magenta,
      darkBase: Color(0xFF112423),
      spliceAngle: 0,
    ),
    // 5: 金盏亮黄 × 孔雀蓝 × 品红撞色
    TieDyeSwatch(
      softBase: Color(0xFFFFFCF2),
      washA: butterWash,
      washB: blushWash,
      boldPrimary: marigold,
      boldAccent: cerulean,
      counterBloom: magenta,
      darkBase: Color(0xFF251E12),
      spliceAngle: 2,
    ),
  ];

  static TieDyeSwatch swatchOf(int index) =>
      swatches[index.abs() % swatches.length];
}

@immutable
class TieDyeSwatch {
  const TieDyeSwatch({
    required this.softBase,
    required this.washA,
    required this.washB,
    required this.boldPrimary,
    required this.boldAccent,
    required this.counterBloom,
    required this.darkBase,
    required this.spliceAngle,
  });

  final Color softBase;
  final Color washA;
  final Color washB;
  final Color boldPrimary;
  final Color boldAccent;
  final Color counterBloom;
  final Color darkBase;
  final int spliceAngle;
}

/// 沿任意 Path 绘制精致的手工拼布虚线缝线。
void _drawStitchPath(
  Canvas canvas,
  Path path,
  Color color, {
  double strokeWidth = 1.25,
  double dash = 5.5,
  double gap = 4.5,
}) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round;

  for (final metric in path.computeMetrics()) {
    double dist = 0;
    while (dist < metric.length) {
      final end = math.min(dist + dash, metric.length);
      canvas.drawPath(metric.extractPath(dist, end), paint);
      dist += dash + gap;
    }
  }
}

/// 绘制一团带「绞缬同心晕环」的真实扎染晕斑。
void _drawShiboriBloom(
  Canvas canvas,
  Offset center,
  double radius,
  Color color, {
  required double coreAlpha,
  double ringBoost = 0.72,
}) {
  if (radius <= 0) return;
  final rect = Rect.fromCircle(center: center, radius: radius);
  final paint = Paint()
    ..shader = RadialGradient(
      colors: [
        color.withValues(alpha: coreAlpha * 0.42),
        color.withValues(alpha: coreAlpha),
        color.withValues(alpha: coreAlpha * ringBoost),
        color.withValues(alpha: coreAlpha * 0.25),
        color.withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.34, 0.58, 0.80, 1.0],
    ).createShader(rect);
  canvas.drawCircle(center, radius, paint);
}

/// 全屏「扎染拼接」画布绘制器（挂载在 `StyleAtmosphereBackdrop` 中，覆盖全 App 所有页面）。
class TieDyeBackdropPainter extends CustomPainter {
  const TieDyeBackdropPainter({
    required this.isDark,
    required this.scenic,
  });

  final bool isDark;
  final bool scenic;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // 1. 织物底色：暖调原胚棉布 / 深靛蓝染夜布
    canvas.drawRect(
      rect,
      Paint()
        ..color = isDark ? const Color(0xFF110D20) : TieDyePalette.creamCloth,
    );

    // 2. 大面积柔和斜切拼布底块（营造“拼接”而非杂乱堆色）
    final topRightPatch = Path()
      ..moveTo(w * 0.38, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * (scenic ? 0.34 : 0.26))
      ..quadraticBezierTo(w * 0.66, h * (scenic ? 0.28 : 0.22), w * 0.38, 0)
      ..close();
    canvas.drawPath(
      topRightPatch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: isDark
              ? [
                  TieDyePalette.magenta.withValues(alpha: 0.26),
                  TieDyePalette.indigo.withValues(alpha: 0.14),
                ]
              : [
                  TieDyePalette.blushWash.withValues(alpha: 0.88),
                  TieDyePalette.butterWash.withValues(alpha: 0.65),
                ],
        ).createShader(rect),
    );

    final midLeftPatch = Path()
      ..moveTo(0, h * 0.20)
      ..quadraticBezierTo(w * 0.58, h * 0.30, w * 0.44, h * 0.60)
      ..lineTo(0, h * 0.68)
      ..close();
    canvas.drawPath(
      midLeftPatch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  TieDyePalette.cerulean.withValues(alpha: 0.20),
                  TieDyePalette.mint.withValues(alpha: 0.12),
                ]
              : [
                  TieDyePalette.skyWash.withValues(alpha: 0.80),
                  TieDyePalette.mintWash.withValues(alpha: 0.58),
                ],
        ).createShader(rect),
    );

    final bottomRightPatch = Path()
      ..moveTo(w, h * 0.54)
      ..quadraticBezierTo(w * 0.46, h * 0.66, w * 0.30, h)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      bottomRightPatch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  TieDyePalette.violet.withValues(alpha: 0.22),
                  TieDyePalette.tangerine.withValues(alpha: 0.16),
                ]
              : [
                  TieDyePalette.lilacWash.withValues(alpha: 0.78),
                  TieDyePalette.peachWash.withValues(alpha: 0.72),
                ],
        ).createShader(rect),
    );

    // 3. 鲜艳扎染绞缬晕圈（高饱和核心 + 柔和外溢，形成鲜明色块呼应）
    final boost = scenic ? 1.15 : 0.90;
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.88, scenic ? 118 : 84),
      w * 0.56,
      TieDyePalette.magenta,
      coreAlpha: (isDark ? 0.32 : 0.28) * boost,
    );
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.10, scenic ? 165 : 120),
      w * 0.52,
      TieDyePalette.cerulean,
      coreAlpha: (isDark ? 0.28 : 0.26) * boost,
    );
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.62, scenic ? 240 : 190),
      w * 0.44,
      TieDyePalette.marigold,
      coreAlpha: (isDark ? 0.20 : 0.28) * boost,
    );
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.16, h * 0.54),
      w * 0.52,
      TieDyePalette.mint,
      coreAlpha: isDark ? 0.22 : 0.24,
    );
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.84, h * 0.74),
      w * 0.58,
      TieDyePalette.indigo,
      coreAlpha: isDark ? 0.30 : 0.20,
    );
    _drawShiboriBloom(
      canvas,
      Offset(w * 0.36, h * 0.92),
      w * 0.54,
      TieDyePalette.tangerine,
      coreAlpha: isDark ? 0.26 : 0.24,
    );

    // 4. 精致拼布缝线（轻盈点缀，强化拼接手工感而不抢内容视线）
    final stitchColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : TieDyePalette.deepIndigo.withValues(alpha: 0.12);

    final seam1 = Path()
      ..moveTo(w * 0.38, 0)
      ..quadraticBezierTo(w * 0.66, h * (scenic ? 0.28 : 0.22), w, h * (scenic ? 0.34 : 0.26));
    _drawStitchPath(canvas, seam1, stitchColor, strokeWidth: 1.2, dash: 6, gap: 6);

    final seam2 = Path()
      ..moveTo(0, h * 0.20)
      ..quadraticBezierTo(w * 0.58, h * 0.30, w * 0.44, h * 0.60);
    _drawStitchPath(canvas, seam2, stitchColor, strokeWidth: 1.1, dash: 5, gap: 6);

    final seam3 = Path()
      ..moveTo(w, h * 0.54)
      ..quadraticBezierTo(w * 0.46, h * 0.66, w * 0.30, h);
    _drawStitchPath(canvas, seam3, stitchColor, strokeWidth: 1.1, dash: 5, gap: 6);
  }

  @override
  bool shouldRepaint(covariant TieDyeBackdropPainter old) =>
      old.isDark != isDark || old.scenic != scenic;
}

/// 扎染拼接卡片容器（用于 Even Keel 风格的 `AppCard`、设置卡、余额卡、课表头卡等）。
///
/// 特色：
///   - 每张卡由柔和底染 + 一角鲜艳扎染拼接色块 + 手工拼布虚线缝线构成
///   - 中间阅读区保持干净透气，保障正文对比度始终清晰
///   - `boldContrast: true` 时切换为深靛蓝/撞色扎染高反差海报卡（如首页主卡、精选卡）
class TieDyePatchworkCard extends StatelessWidget {
  const TieDyePatchworkCard({
    super.key,
    required this.child,
    required this.radius,
    this.patchIndex = 0,
    this.padding,
    this.margin,
    this.boldContrast = false,
    this.tintOverride,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final double radius;
  final int patchIndex;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool boldContrast;
  final Color? tintOverride;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final swatch = TieDyePalette.swatchOf(patchIndex);
    final borderRadius = BorderRadius.circular(radius);

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: (boldContrast
                    ? TieDyePalette.deepIndigo
                    : swatch.boldPrimary)
                .withValues(alpha: isDark ? 0.36 : (boldContrast ? 0.24 : 0.11)),
            blurRadius: boldContrast ? 26 : 18,
            spreadRadius: -2,
            offset: Offset(0, boldContrast ? 12 : 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
        child: CustomPaint(
          painter: _TieDyeCardPainter(
            swatch: swatch,
            isDark: isDark,
            boldContrast: boldContrast,
            tintOverride: tintOverride,
            radius: radius,
          ),
          child: padding != null ? Padding(padding: padding!, child: child) : child,
        ),
      ),
    );
  }
}

class _TieDyeCardPainter extends CustomPainter {
  const _TieDyeCardPainter({
    required this.swatch,
    required this.isDark,
    required this.boldContrast,
    required this.tintOverride,
    required this.radius,
  });

  final TieDyeSwatch swatch;
  final bool isDark;
  final bool boldContrast;
  final Color? tintOverride;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    if (boldContrast) {
      // 大胆高反差深靛蓝 × 电光品红 × 松石蓝 × 薄荷扎染多块拼接（用于首页主卡等）
      canvas.drawRect(rect, Paint()..color = TieDyePalette.deepIndigo);

      // 左上斜切拼块：电光靛紫 → 鲜艳品红
      final patchA = Path()
        ..moveTo(0, 0)
        ..lineTo(w * 0.56, 0)
        ..quadraticBezierTo(w * 0.34, h * 0.44, 0, h * 0.62)
        ..close();
      canvas.drawPath(
        patchA,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF6B3FFF),
              Color(0xFFFF2E88),
            ],
          ).createShader(rect),
      );

      // 右侧斜切拼块：孔雀松石 → 翠绿薄荷
      final patchB = Path()
        ..moveTo(w * 0.64, 0)
        ..lineTo(w, 0)
        ..lineTo(w, h)
        ..lineTo(w * 0.58, h)
        ..quadraticBezierTo(w * 0.78, h * 0.48, w * 0.64, 0)
        ..close();
      canvas.drawPath(
        patchB,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              Color(0xFF00B8FF),
              Color(0xFF0EDB94),
            ],
          ).createShader(rect),
      );

      // 底部暖阳橘扎染晕圈 + 中央深紫柔光遮罩（确保白色数字高对比可读）
      _drawShiboriBloom(
        canvas,
        Offset(w * 0.34, h * 0.92),
        w * 0.36,
        TieDyePalette.tangerine,
        coreAlpha: 0.62,
      );
      _drawShiboriBloom(
        canvas,
        Offset(w * 0.82, h * 0.18),
        w * 0.30,
        TieDyePalette.marigold,
        coreAlpha: 0.48,
      );

      // 中央深邃阅读护盾（让三项数据数字始终清晰锐利）
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, -0.05),
            radius: 0.85,
            colors: [
              TieDyePalette.deepIndigo.withValues(alpha: 0.58),
              TieDyePalette.deepIndigo.withValues(alpha: 0.22),
            ],
          ).createShader(rect),
      );

      // 白色手工拼布缝线
      final seamA = Path()
        ..moveTo(w * 0.56, 0)
        ..quadraticBezierTo(w * 0.34, h * 0.44, 0, h * 0.62);
      final seamB = Path()
        ..moveTo(w * 0.64, 0)
        ..quadraticBezierTo(w * 0.78, h * 0.48, w * 0.58, h);
      _drawStitchPath(
        canvas,
        seamA,
        Colors.white.withValues(alpha: 0.58),
        strokeWidth: 1.35,
        dash: 5.5,
        gap: 4.5,
      );
      _drawStitchPath(
        canvas,
        seamB,
        Colors.white.withValues(alpha: 0.52),
        strokeWidth: 1.35,
        dash: 5.5,
        gap: 4.5,
      );
      return;
    }

    // ---- 常规卡片：柔和织物底染 + 鲜艳角落扎染拼布 + 虚线缝线 ----
    final baseColor = tintOverride ?? (isDark ? swatch.darkBase : swatch.softBase);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  baseColor,
                  Color.alphaBlend(
                    swatch.boldPrimary.withValues(alpha: 0.14),
                    baseColor,
                  ),
                ]
              : [
                  baseColor,
                  Color.alphaBlend(swatch.washA.withValues(alpha: 0.42), Colors.white),
                ],
        ).createShader(rect),
    );

    // 轻柔背景扎染晕圈（柔和层次）
    _drawShiboriBloom(
      canvas,
      Offset(
        swatch.spliceAngle.isEven ? w * 0.12 : w * 0.86,
        swatch.spliceAngle < 2 ? h * 0.86 : h * 0.18,
      ),
      math.max(w, h) * 0.48,
      swatch.boldAccent,
      coreAlpha: isDark ? 0.18 : 0.16,
    );

    // 角落鲜艳斜切拼布（保持在边缘 22%-34%，大胆撞色同时绝不遮挡正文阅读）
    final Path cornerPatch;
    final Path seamLine;
    switch (swatch.spliceAngle % 4) {
      case 0: // 右上角鲜艳拼布
        cornerPatch = Path()
          ..moveTo(w * 0.74, 0)
          ..lineTo(w, 0)
          ..lineTo(w, h * 0.54)
          ..quadraticBezierTo(w * 0.82, h * 0.30, w * 0.74, 0)
          ..close();
        seamLine = Path()
          ..moveTo(w * 0.74, 0)
          ..quadraticBezierTo(w * 0.82, h * 0.30, w, h * 0.54);
      case 1: // 左下角鲜艳拼布
        cornerPatch = Path()
          ..moveTo(0, h * 0.48)
          ..quadraticBezierTo(w * 0.18, h * 0.72, w * 0.28, h)
          ..lineTo(0, h)
          ..close();
        seamLine = Path()
          ..moveTo(0, h * 0.48)
          ..quadraticBezierTo(w * 0.18, h * 0.72, w * 0.28, h);
      case 2: // 右下角鲜艳拼布
        cornerPatch = Path()
          ..moveTo(w, h * 0.44)
          ..quadraticBezierTo(w * 0.82, h * 0.72, w * 0.70, h)
          ..lineTo(w, h)
          ..close();
        seamLine = Path()
          ..moveTo(w, h * 0.44)
          ..quadraticBezierTo(w * 0.82, h * 0.72, w * 0.70, h);
      default: // 左上角鲜艳拼布
        cornerPatch = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.26, 0)
          ..quadraticBezierTo(w * 0.16, h * 0.34, 0, h * 0.52)
          ..close();
        seamLine = Path()
          ..moveTo(w * 0.26, 0)
          ..quadraticBezierTo(w * 0.16, h * 0.34, 0, h * 0.52);
    }

    canvas.drawPath(
      cornerPatch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            swatch.boldPrimary.withValues(alpha: isDark ? 0.38 : 0.28),
            swatch.counterBloom.withValues(alpha: isDark ? 0.34 : 0.26),
          ],
        ).createShader(rect),
    );

    _drawStitchPath(
      canvas,
      seamLine,
      swatch.boldPrimary.withValues(alpha: isDark ? 0.55 : 0.36),
      strokeWidth: 1.15,
      dash: 4.5,
      gap: 4.0,
    );

    // 轻微拼布外描边（让柔和卡片在扎染底布上轮廓利落）
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(math.max(0, radius - 0.5)),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : swatch.boldPrimary.withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant _TieDyeCardPainter old) =>
      old.swatch != swatch ||
      old.isDark != isDark ||
      old.boldContrast != boldContrast ||
      old.tintOverride != tintOverride ||
      old.radius != radius;
}

/// 课表小块 / 服务小徽章用的双色扎染拼接底纹绘制器。
///
/// 每格课程都呈现「双色撞色/柔和扎染拼接 + 绞缬晕圈 + 细拼布缝线」，
/// 兼顾高鲜艳度与课程文字清晰可读。
class TieDyeCourseTile extends StatelessWidget {
  const TieDyeCourseTile({
    super.key,
    required this.child,
    required this.radius,
    required this.paletteIndex,
    required this.dimmed,
    required this.isDark,
    this.shadows,
  });

  final Widget child;
  final double radius;
  final int paletteIndex;
  final bool dimmed;
  final bool isDark;
  final List<BoxShadow>? shadows;

  /// 根据色板下标决定该课表块是「柔和粉彩底」还是「大胆撞色深/亮底」，并返回对应文字色。
  static bool isBoldContrastTile(int paletteIndex, {required bool dimmed}) {
    if (dimmed) return false;
    // 每 3 门课里混入 1 块高反差鲜艳撞色块，其余为柔和粉彩扎染块 —— 既有柔和又有反差！
    return paletteIndex.abs() % 3 == 0;
  }

  @override
  Widget build(BuildContext context) {
    final swatch = TieDyePalette.swatchOf(paletteIndex);
    final bold = isBoldContrastTile(paletteIndex, dimmed: dimmed);
    final br = BorderRadius.circular(radius);

    return Container(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: br,
        child: CustomPaint(
          painter: _TieDyeCourseTilePainter(
            swatch: swatch,
            bold: bold,
            dimmed: dimmed,
            isDark: isDark,
            radius: radius,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _TieDyeCourseTilePainter extends CustomPainter {
  const _TieDyeCourseTilePainter({
    required this.swatch,
    required this.bold,
    required this.dimmed,
    required this.isDark,
    required this.radius,
  });

  final TieDyeSwatch swatch;
  final bool bold;
  final bool dimmed;
  final bool isDark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    if (dimmed) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = isDark
              ? const Color(0xFF231F36).withValues(alpha: 0.85)
              : const Color(0xFFEEE9E1).withValues(alpha: 0.90),
      );
      return;
    }

    if (bold) {
      // 高反差鲜艳撞色拼布块（白色文字在上面极度清晰）
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              swatch.boldPrimary,
              Color.lerp(swatch.boldPrimary, TieDyePalette.deepIndigo, 0.28)!,
            ],
          ).createShader(rect),
      );

      final splice = Path()
        ..moveTo(w * 0.25, h)
        ..quadraticBezierTo(w * 0.62, h * 0.62, w, h * 0.42)
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(
        splice,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomRight,
            colors: [
              swatch.boldAccent,
              swatch.counterBloom,
            ],
          ).createShader(rect),
      );

      _drawShiboriBloom(
        canvas,
        Offset(w * 0.80, h * 0.20),
        w * 0.55,
        swatch.counterBloom,
        coreAlpha: 0.45,
      );

      final seam = Path()
        ..moveTo(w * 0.25, h)
        ..quadraticBezierTo(w * 0.62, h * 0.62, w, h * 0.42);
      _drawStitchPath(
        canvas,
        seam,
        Colors.white.withValues(alpha: 0.55),
        strokeWidth: 1.0,
        dash: 3.5,
        gap: 3.0,
      );
    } else {
      // 柔和双色粉彩扎染拼接块（深墨字在上面柔和清爽）
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    Color.alphaBlend(
                      swatch.boldPrimary.withValues(alpha: 0.34),
                      swatch.darkBase,
                    ),
                    Color.alphaBlend(
                      swatch.boldAccent.withValues(alpha: 0.26),
                      swatch.darkBase,
                    ),
                  ]
                : [
                    swatch.washA,
                    swatch.softBase,
                  ],
          ).createShader(rect),
      );

      final splice = Path()
        ..moveTo(0, h * 0.62)
        ..quadraticBezierTo(w * 0.56, h * 0.52, w, h * 0.78)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(
        splice,
        Paint()
          ..color = isDark
              ? swatch.boldAccent.withValues(alpha: 0.32)
              : swatch.washB.withValues(alpha: 0.92),
      );

      _drawShiboriBloom(
        canvas,
        Offset(w * 0.85, h * 0.16),
        w * 0.55,
        swatch.boldPrimary,
        coreAlpha: isDark ? 0.38 : 0.28,
      );

      final seam = Path()
        ..moveTo(0, h * 0.62)
        ..quadraticBezierTo(w * 0.56, h * 0.52, w, h * 0.78);
      _drawStitchPath(
        canvas,
        seam,
        swatch.boldPrimary.withValues(alpha: isDark ? 0.52 : 0.35),
        strokeWidth: 0.95,
        dash: 3.5,
        gap: 3.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TieDyeCourseTilePainter old) =>
      old.swatch != swatch ||
      old.bold != bold ||
      old.dimmed != dimmed ||
      old.isDark != isDark ||
      old.radius != radius;
}

/// Even Keel 扎染拼接悬浮底部导航胶囊。
///
/// 胶囊壳自带双端扎染水彩晕染与精致拼布外缝线；每个 Tab 选中时滑块动态切入
/// 对应的鲜艳撞色扎染渐变（首页电光靛紫×品红、消息暖橘×品红、课表孔雀蓝×薄荷、
/// 服务酸青×松石、我的丁香紫×莓果），整栏既有柔和织物底又具鲜活反差！
class TieDyePatchworkDock extends StatelessWidget {
  const TieDyePatchworkDock({
    super.key,
    required this.visible,
    required this.current,
    required this.controllers,
    required this.onSelect,
  });

  final List<NavPage> visible;
  final NavPage current;
  final Map<NavPage, AnimationController> controllers;
  final ValueChanged<NavPage> onSelect;

  static List<Color> _activeColorsFor(NavPage page) => switch (page) {
        NavPage.home => const [TieDyePalette.indigo, TieDyePalette.magenta],
        NavPage.message => const [TieDyePalette.magenta, TieDyePalette.tangerine],
        NavPage.course => const [TieDyePalette.cerulean, TieDyePalette.indigo],
        NavPage.service => const [TieDyePalette.mint, TieDyePalette.cerulean],
        NavPage.user => const [TieDyePalette.violet, TieDyePalette.magenta],
      };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final activeIdx = visible.indexOf(current).clamp(0, visible.length - 1);
    final activeGrad = _activeColorsFor(current);

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 4, 14, bottomInset + 10),
      child: Container(
        height: 62,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: activeGrad.first.withValues(alpha: t.isDark ? 0.35 : 0.22),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: CustomPaint(
            painter: _TieDyeDockShellPainter(isDark: t.isDark),
            child: LayoutBuilder(
              builder: (context, box) {
                final itemW = box.maxWidth / math.max(visible.length, 1);
                return Stack(
                  children: [
                    // 鲜艳扎染渐变选中滑块
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      left: itemW * activeIdx + 4,
                      top: 4,
                      bottom: 4,
                      width: itemW - 8,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: activeGrad,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: activeGrad.first.withValues(alpha: 0.36),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Row(
                        children: [
                          for (final p in visible)
                            Expanded(
                              child: _TieDyeNavButton(
                                page: p,
                                selected: p == current,
                                controller: controllers[p]!,
                                onTap: () => onSelect(p),
                                isDark: t.isDark,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TieDyeDockShellPainter extends CustomPainter {
  const _TieDyeDockShellPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..color = isDark
            ? const Color(0xF01C1633)
            : const Color(0xF5FFFDF8),
    );
    _drawShiboriBloom(
      canvas,
      Offset(size.width * 0.08, size.height * 0.5),
      size.height * 1.4,
      TieDyePalette.magenta,
      coreAlpha: isDark ? 0.24 : 0.16,
    );
    _drawShiboriBloom(
      canvas,
      Offset(size.width * 0.50, size.height * 0.1),
      size.height * 1.3,
      TieDyePalette.marigold,
      coreAlpha: isDark ? 0.16 : 0.16,
    );
    _drawShiboriBloom(
      canvas,
      Offset(size.width * 0.92, size.height * 0.5),
      size.height * 1.4,
      TieDyePalette.cerulean,
      coreAlpha: isDark ? 0.24 : 0.16,
    );
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.75),
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.16)
            : TieDyePalette.indigo.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(covariant _TieDyeDockShellPainter old) =>
      old.isDark != isDark;
}

class _TieDyeNavButton extends StatelessWidget {
  const _TieDyeNavButton({
    required this.page,
    required this.selected,
    required this.controller,
    required this.onTap,
    required this.isDark,
  });

  final NavPage page;
  final bool selected;
  final AnimationController controller;
  final VoidCallback onTap;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final inactiveColor = isDark
        ? const Color(0xFFA7A0C8)
        : const Color(0xFF5D567A);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final v = controller.value.clamp(0.0, 1.0);
        final scale = 1.0 + Curves.easeOutBack.transform(v) * 0.12;
        return Pressable(
          onTap: onTap,
          scale: 0.92,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Icon(
                    selected ? page.activeIcon : page.icon,
                    size: 22,
                    color: selected ? Colors.white : inactiveColor,
                  ),
                ),
                const SizedBox(height: 2),
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                  S.t('nav_${page.id}'),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? Colors.white : inactiveColor,
                  ),
                ))),
              ],
            ),
          ),
        );
      },
    );
  }
}
