import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/page_tint.dart';
import 'hand_drawn_backgrounds.dart';
import 'bisque_drip_chrome.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';

extension StyledAppBarColor on BuildContext {
  /// 经典版保留实体标题栏，其他风格沿用页面画布。
  Color get styledBarColor =>
      designStyle.isClassic ? cardColor : Colors.transparent;
}

/// 普通二级页的标题栏和正文共用画布。页面本身保持不透明，底图远离滚动内容。
/// 课表、天气、相机等有独立底图的页面自行决定背景层的位置。
class StyledPageScaffold extends StatelessWidget {
  const StyledPageScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.previewTint,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final Color? previewTint;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.scaffoldColor,
      child: StyleAtmosphereBackdrop(
        previewTint: previewTint,
        // 纸纹从标题栏下方开始。雾光和扎染则延伸到透明标题栏。
        paperInset: appBar == null || !context.designStyle.isClassic
            ? 0
            : AppBar.preferredHeightFor(context, appBar!.preferredSize) +
                MediaQuery.paddingOf(context).top,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          floatingActionButton: floatingActionButton,
          bottomNavigationBar: bottomNavigationBar,
          body: body,
        ),
      ),
    );
  }
}

/// 画布位于卡片之下，不参与滚动、点击或弹窗绘制。
class StyleAtmosphereBackdrop extends StatelessWidget {
  const StyleAtmosphereBackdrop({
    super.key,
    required this.child,
    this.scenic = false,
    this.enabled = true,
    this.paperInset = 0,
    this.previewTint,
  });

  final Widget child;
  final bool enabled;
  final bool scenic;
  final double paperInset;

  /// 设置页拖动时仅更新当前画布，松手再切换全局主题。
  final Color? previewTint;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 背景占用固定槽位，切换风格时不重建列表与表单。
        Positioned.fill(
          child: IgnorePointer(
            child: _background(t),
          ),
        ),
        child,
      ],
    );
  }

  Widget _background(DesignTokens t) {
    if (!enabled) return const SizedBox.shrink();
    if (t.style.isClassic) {
      final paper = Padding(
        padding: EdgeInsets.only(top: paperInset),
        child: HandDrawnBackgroundLayer(isDark: t.isDark),
      );
      final gradient = PageTint.gradient(
          previewTint ?? AppTheme.backgroundSeed(t.isDark), t.isDark);
      if (gradient == null) return paper;
      return DecoratedBox(
        decoration: BoxDecoration(gradient: gradient),
        child: paper,
      );
    }
    if (!t.hasAtmosphereBackdrop) return const SizedBox.shrink();
    final CustomPainter painter = switch (t.style) {
      AppDesignStyle.evenKeel =>
        TieDyeBackdropPainter(isDark: t.isDark, scenic: scenic),
      AppDesignStyle.bisqueDrip =>
        BisqueSpeckleBackdropPainter(isDark: t.isDark, scenic: scenic),
      AppDesignStyle.native when t.isNativeGlass =>
        _NativeAtmospherePainter(tokens: t, scenic: scenic),
      _ => LiquidChromeBackdropPainter(isDark: t.isDark, scenic: scenic),
    };
    return RepaintBoundary(
      child: ClipRect(child: CustomPaint(painter: painter)),
    );
  }
}

class _NativeAtmospherePainter extends CustomPainter {
  const _NativeAtmospherePainter({
    required this.tokens,
    required this.scenic,
  });

  final DesignTokens tokens;
  final bool scenic;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final dark = tokens.isDark;

    // 1. iOS 26 Sky / Midnight 液态渐变底布（提供足够丰富的色相梯度供液态玻璃折射提饱和）
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [
                Color(0xFF0A1428),
                Color(0xFF0B0F1F),
                Color(0xFF080C15),
              ]
            : const [
                Color(0xFFD6EAFF),
                Color(0xFFEDF2FC),
                Color(0xFFF3F6FB),
              ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // 2. 顶部天光天青色流体光带（让顶部导航按钮与 Hero 玻璃卡折射出清晰天际线）
    void drawOrb(Offset center, double radius, Color color, double alpha) {
      final p = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.36),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, p);
    }

    final w = size.width;
    final h = size.height;

    if (dark) {
      drawOrb(
        Offset(w * 0.16, scenic ? 115 : 80),
        w * (scenic ? 0.72 : 0.56),
        const Color(0xFF1D6BFF),
        scenic ? 0.44 : 0.30,
      );
      drawOrb(
        Offset(w * 0.86, scenic ? 185 : 130),
        w * 0.62,
        const Color(0xFF6D4AFF),
        scenic ? 0.36 : 0.24,
      );
      drawOrb(
        Offset(w * 0.78, h * 0.56),
        w * 0.55,
        const Color(0xFF0EA5E9),
        0.22,
      );
      // 底部微光色带，让悬浮 LiquidGlassTabBar 下方始终有可折射的极光色彩
      drawOrb(
        Offset(w * 0.26, h * 0.90),
        w * 0.58,
        const Color(0xFF2563EB),
        0.26,
      );
      drawOrb(
        Offset(w * 0.78, h * 0.92),
        w * 0.48,
        const Color(0xFF7C3AED),
        0.22,
      );
    } else {
      // 浅色 iOS 26 Glacial Sky + Periwinkle + Sunlit Apricot 流体网格光斑
      drawOrb(
        Offset(w * 0.14, scenic ? 105 : 70),
        w * (scenic ? 0.76 : 0.60),
        const Color(0xFF5EB8FF),
        scenic ? 0.42 : 0.28,
      );
      drawOrb(
        Offset(w * 0.88, scenic ? 145 : 100),
        w * (scenic ? 0.62 : 0.50),
        const Color(0xFFFFC278),
        scenic ? 0.46 : 0.30,
      );
      drawOrb(
        Offset(w * 0.54, scenic ? 290 : 230),
        w * 0.66,
        const Color(0xFF9FB4FF),
        scenic ? 0.30 : 0.20,
      );
      // 中下段轻柔青蓝与薰衣草光晕，保证列表卡片与底部悬浮液态玻璃栏持续折射色彩
      drawOrb(
        Offset(w * 0.18, h * 0.64),
        w * 0.58,
        const Color(0xFF7DD3FC),
        0.24,
      );
      drawOrb(
        Offset(w * 0.82, h * 0.84),
        w * 0.62,
        const Color(0xFFA5B4FC),
        0.28,
      );
      drawOrb(
        Offset(w * 0.32, h * 0.94),
        w * 0.52,
        const Color(0xFF60A5FA),
        0.22,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NativeAtmospherePainter oldDelegate) =>
      oldDelegate.tokens != tokens || oldDelegate.scenic != scenic;
}

/// Stompbox Gig 招牌倾斜贴纸（2.5pt 粗黑边 + 4pt 实黑硬投影 + 旋转 -6°..+7°）。
class StompboxSticker extends StatelessWidget {
  const StompboxSticker({
    super.key,
    required this.text,
    this.color = DesignTokens.stompboxGreen,
    this.angleDegrees = -4.0,
    this.fontSize = 11,
  });

  final String text;
  final Color color;
  final double angleDegrees;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angleDegrees * math.pi / 180,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * 0.7,
          vertical: fontSize * 0.35,
        ),
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: DesignTokens.stompboxInk, width: 2.2),
          boxShadow: const [
            BoxShadow(
              color: DesignTokens.stompboxInk,
              offset: Offset(3.5, 3.5),
              blurRadius: 0,
            ),
          ],
        ),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            height: 1.0,
            letterSpacing: 0.4,
            color: DesignTokens.stompboxInk,
          ),
        ),
      ),
    );
  }
}

/// Even Keel 招牌平衡木图示：在墨紫主卡里展示今日待办完成偏向。
///
/// 按 `docs/design/styles/even-keel.md` 第 4 节绘制：
/// 左侧珊瑚亮球（待完成），右侧薄荷亮球（已完成），中间三角支点与 4.5° 倾斜半透明横梁。
class EvenKeelTiltBeam extends StatelessWidget {
  const EvenKeelTiltBeam({
    super.key,
    required this.completed,
    required this.total,
  });

  final int completed;
  final int total;

  @override
  Widget build(BuildContext context) {
    final ratio = total <= 0 ? 0.5 : (completed / total).clamp(0.0, 1.0);
    // ratio 0 -> 左倾 -5°，ratio 1 -> 右倾 +5°
    final tiltDeg = (ratio - 0.5) * 10.0;
    return SizedBox(
      height: 36,
      child: CustomPaint(
        size: const Size(double.infinity, 36),
        painter: _EvenKeelTiltBeamPainter(
          tiltRadians: tiltDeg * math.pi / 180,
          leftWeightRatio: total <= 0 ? 0.45 : (1 - ratio).clamp(0.25, 0.85),
          rightWeightRatio: total <= 0 ? 0.45 : ratio.clamp(0.25, 0.85),
        ),
      ),
    );
  }
}

class _EvenKeelTiltBeamPainter extends CustomPainter {
  const _EvenKeelTiltBeamPainter({
    required this.tiltRadians,
    required this.leftWeightRatio,
    required this.rightWeightRatio,
  });

  final double tiltRadians;
  final double leftWeightRatio;
  final double rightWeightRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final pivotY = size.height - 13;

    // 1. 中心支点三角
    final tri = Path()
      ..moveTo(cx, pivotY)
      ..lineTo(cx - 8, size.height - 2)
      ..lineTo(cx + 8, size.height - 2)
      ..close();
    canvas.drawPath(
      tri,
      Paint()..color = Colors.white.withValues(alpha: 0.52),
    );

    // 2. 旋转平衡梁与两端重量圆球
    canvas.save();
    canvas.translate(cx, pivotY);
    canvas.rotate(tiltRadians);

    final halfLen = (size.width * 0.42).clamp(48.0, 120.0);
    final beamRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: halfLen * 2, height: 4.5),
      const Radius.circular(99),
    );
    canvas.drawRRect(
      beamRect,
      Paint()..color = Colors.white.withValues(alpha: 0.28),
    );

    // 左球：珊瑚亮色（待完成）
    final leftR = 5.0 + 4.5 * leftWeightRatio;
    canvas.drawCircle(
      Offset(-halfLen + leftR + 4, -leftR - 2.5),
      leftR,
      Paint()..color = DesignTokens.evenKeelCoralGlow,
    );

    // 右球：薄荷亮色（已完成）
    final rightR = 5.0 + 5.5 * rightWeightRatio;
    canvas.drawCircle(
      Offset(halfLen - rightR - 4, -rightR - 2.5),
      rightR,
      Paint()..color = DesignTokens.evenKeelMintGlow,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EvenKeelTiltBeamPainter old) =>
      old.tiltRadians != tiltRadians ||
      old.leftWeightRatio != leftWeightRatio ||
      old.rightWeightRatio != rightWeightRatio;
}

/// 金额拆分展示（Even Keel 风格把小数部分缩到 62% 字号与 58% 透明度；
/// Native 风格把 `¥` 符号缩为 Ink 2 单位色）。
class StyledAmountText extends StatelessWidget {
  const StyledAmountText({
    super.key,
    required this.value,
    this.fontSize = 20,
    this.color,
  });

  final String value;
  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final mainColor = color ?? context.textPrimary;
    final trimmed = value.trim();

    if (t.style == AppDesignStyle.native && trimmed.startsWith('¥')) {
      final rest = trimmed.substring(1).trim();
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '¥ ',
              style: TextStyle(
                fontSize: fontSize * 0.56,
                fontWeight: FontWeight.w500,
                color: t.inkSecondary,
              ),
            ),
            TextSpan(
              text: rest,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: mainColor,
              ),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    if (t.splitDecimals) {
      final dotIdx = trimmed.indexOf('.');
      if (dotIdx > 0 && dotIdx < trimmed.length - 1) {
        final whole = trimmed.substring(0, dotIdx);
        final dec = trimmed.substring(dotIdx);
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: whole,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: mainColor,
                ),
              ),
              TextSpan(
                text: dec,
                style: TextStyle(
                  fontSize: fontSize * 0.62,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: mainColor.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      }
    }

    return Text(
      trimmed,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: t.figureWeight,
        letterSpacing: t.style == AppDesignStyle.stompboxGig ? -0.3 : 0.4,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: mainColor,
      ),
    );
  }
}

/// 外观设置页里的 4 套设计风格微缩实时预览画布（纯 Widget 绘制，零图片依赖）。
class DesignStyleMiniPreview extends StatelessWidget {
  const DesignStyleMiniPreview({
    super.key,
    required this.style,
    required this.isDark,
  });

  final AppDesignStyle style;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final t = DesignTokens.of(style, isDark: isDark, nativeFinish: AppTheme.nativeFinish);
    return ClipRRect(
      borderRadius:
          BorderRadius.circular(style == AppDesignStyle.stompboxGig ? 2 : 10),
      child: Container(
        height: 96,
        color: t.canvas,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (t.isNativeGlass)
              Positioned.fill(
                child: CustomPaint(painter: _NativeAtmospherePainter(tokens: t, scenic: true)),
              )
            else if (style == AppDesignStyle.native)
              Positioned.fill(
                child: CustomPaint(
                  painter:
                      LiquidChromeBackdropPainter(isDark: isDark, scenic: true),
                ),
              )
            else if (style == AppDesignStyle.evenKeel)
              Positioned.fill(
                child: CustomPaint(
                  painter: TieDyeBackdropPainter(isDark: isDark, scenic: true),
                ),
              )
            else if (style == AppDesignStyle.bisqueDrip)
              Positioned.fill(
                child: CustomPaint(
                  painter: BisqueSpeckleBackdropPainter(
                      isDark: isDark, scenic: true),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 顶部标题条 + 风格主卡
                  Expanded(child: _buildHero(t)),
                  const SizedBox(height: 5),
                  // 两条模拟列表项
                  _buildMiniList(t),
                  const SizedBox(height: 5),
                  // 底部导航微缩示意
                  _buildMiniDock(t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(DesignTokens t) {
    switch (style) {
      case AppDesignStyle.native when t.isNativeGlass:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: t.isDark
                  ? [
                      Colors.white.withValues(alpha: 0.22),
                      Colors.white.withValues(alpha: 0.08),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.72),
                      Colors.white.withValues(alpha: 0.30),
                    ],
            ),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: Colors.white.withValues(alpha: t.isDark ? 0.32 : 0.90),
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0E1B30)
                    .withValues(alpha: t.isDark ? 0.35 : 0.08),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('3',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              height: 1,
                              color: t.ink)),
                      const SizedBox(width: 2),
                      Text('节',
                          style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w500,
                              color: t.inkSecondary)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: t.accent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: t.ctaFill,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.65),
                    width: 0.8,
                  ),
                ),
              ),
            ],
          ),
        );

      case AppDesignStyle.native:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                LiquidChromePalette.pearl,
                LiquidChromePalette.peach,
                LiquidChromePalette.steel,
                LiquidChromePalette.voidBlack,
                LiquidChromePalette.steel,
              ],
              stops: [0.0, 0.24, 0.48, 0.72, 1.0],
            ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: LiquidChromePalette.rimBright.withValues(alpha: 0.88),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: LiquidChromePalette.voidBlack
                    .withValues(alpha: t.isDark ? 0.55 : 0.22),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('phase : 0.42',
                      style: TextStyle(
                          fontSize: 7.5,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                          color: Colors.white)),
                  SizedBox(height: 2),
                  Text('3 节',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                          color: Colors.white)),
                ],
              ),
              const Spacer(),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      LiquidChromePalette.rimBright,
                      LiquidChromePalette.steel,
                    ],
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 0.8),
                ),
              ),
            ],
          ),
        );

      case AppDesignStyle.stompboxGig:
        return Container(
          margin: const EdgeInsets.only(right: 3, bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: DesignTokens.stompboxCobalt,
            border: Border.all(color: DesignTokens.stompboxInk, width: 1.8),
            boxShadow: const [
              BoxShadow(
                color: DesignTokens.stompboxInk,
                offset: Offset(2.5, 2.5),
                blurRadius: 0,
              ),
            ],
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('TODAY',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            height: 1,
                            color: Colors.white)),
                    Text('3 CLASS',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            height: 1.1,
                            color: DesignTokens.stompboxYellow)),
                  ],
                ),
              ),
              Transform.rotate(
                angle: -0.09,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: DesignTokens.stompboxGreen,
                    border:
                        Border.all(color: DesignTokens.stompboxInk, width: 1.2),
                  ),
                  child: const Text('LIVE',
                      style: TextStyle(
                          fontSize: 6.5,
                          fontWeight: FontWeight.w900,
                          color: DesignTokens.stompboxInk)),
                ),
              ),
            ],
          ),
        );

      case AppDesignStyle.evenKeel:
        return TieDyePatchworkCard(
          radius: 11,
          boldContrast: true,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('3/4',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          height: 1,
                          color: Colors.white)),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: TieDyePalette.tangerine,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Container(
                        width: 14,
                        height: 2.5,
                        color: Colors.white54,
                      ),
                      const SizedBox(width: 3),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: TieDyePalette.mint,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              Container(
                width: 14,
                height: 14,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [TieDyePalette.magenta, TieDyePalette.marigold],
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );

      case AppDesignStyle.bisqueDrip:
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.cardStrokeColor, width: 0.75),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: const BisqueGlazePourPainter(
                    glaze: BisqueGlaze.cobalt,
                    bandHeight: 15,
                    fillet: 3.5,
                    drips: [
                      BisqueDripSpec(xFraction: 0.16, width: 8, length: 14),
                      BisqueDripSpec(xFraction: 0.42, width: 6.5, length: 8),
                      BisqueDripSpec(xFraction: 0.74, width: 9, length: 18),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(7, 16, 7, 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('3 节',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              height: 1.0,
                              color: t.ink)),
                      const Spacer(),
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: t.well,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: t.ink.withValues(alpha: 0.28),
                            width: 0.8,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text('92',
                            style: TextStyle(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w800,
                                color: t.ink)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

      case AppDesignStyle.stubClub:
        return Transform.rotate(
          angle: -0.02,
          child: CustomPaint(
            painter: _MiniStubTicketPainter(
              fill: StubClubPalette.tomato,
              stroke: t.cardStrokeColor,
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('TODAY',
                            style: TextStyle(
                                fontSize: 6.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                                color: StubClubPalette.canvas)),
                        Text('3 节课.',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                                color: StubClubPalette.canvas)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    child: Center(
                      child: Text('03',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: StubClubPalette.canvas)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

      case AppDesignStyle.lilacBento:
        return Row(
          children: [
            Expanded(
              flex: 3,
              child: Container(
                margin: const EdgeInsets.only(right: 2, bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: LilacBentoPalette.tomato,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.cardStrokeColor, width: 1.6),
                  boxShadow: [
                    BoxShadow(
                      color: t.isDark
                          ? const Color(0xFF07050E)
                          : LilacBentoPalette.ink,
                      offset: const Offset(2, 2.5),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('TODAY',
                        style: TextStyle(
                            fontSize: 6.5,
                            fontWeight: FontWeight.w900,
                            color: LilacBentoPalette.ink)),
                    Text('3 节',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            color: LilacBentoPalette.cream)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 2,
              child: Container(
                margin: const EdgeInsets.only(right: 2, bottom: 2),
                decoration: BoxDecoration(
                  color: LilacBentoPalette.lime,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.cardStrokeColor, width: 1.6),
                  boxShadow: [
                    BoxShadow(
                      color: t.isDark
                          ? const Color(0xFF07050E)
                          : LilacBentoPalette.ink,
                      offset: const Offset(2, 2.5),
                      blurRadius: 0,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Text('85%',
                    style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        color: LilacBentoPalette.ink)),
              ),
            ),
          ],
        );

      case AppDesignStyle.classic:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: t.hairline, width: 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _miniDotBar(const Color(0xFF3B82F6), t.ink),
              _miniDotBar(const Color(0xFF10B981), t.ink),
              _miniDotBar(const Color(0xFFF59E0B), t.ink),
            ],
          ),
        );
    }
  }

  Widget _miniDotBar(Color dot, Color bar) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(height: 3),
          Container(
            width: 14,
            height: 3,
            decoration: BoxDecoration(
              color: bar.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      );

  Widget _buildMiniList(DesignTokens t) {
    final isStomp = style == AppDesignStyle.stompboxGig;
    final isLilac = style == AppDesignStyle.lilacBento;
    final isStub = style == AppDesignStyle.stubClub;
    return Container(
      height: 16,
      margin: (isStomp || isLilac)
          ? const EdgeInsets.only(right: 2.5, bottom: 1.5)
          : EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: isLilac
            ? (t.isDark ? t.surface : LilacBentoPalette.sky)
            : (isStub ? StubClubPalette.mustard : t.surface),
        borderRadius: BorderRadius.circular(
          isStomp ? 0 : (isLilac ? 8 : (isStub ? 6 : 7)),
        ),
        border: t.hasCardBorder
            ? Border.all(
                color: isStomp ? DesignTokens.stompboxInk : t.cardStrokeColor,
                width: (isStomp || isLilac) ? 1.5 : (isStub ? 1.1 : 0.7),
              )
            : null,
        boxShadow: isStomp
            ? const [
                BoxShadow(
                  color: DesignTokens.stompboxInk,
                  offset: Offset(2, 2),
                  blurRadius: 0,
                ),
              ]
            : (isLilac
                ? [
                    BoxShadow(
                      color: t.isDark
                          ? const Color(0xFF07050E)
                          : LilacBentoPalette.ink,
                      offset: const Offset(2, 2),
                      blurRadius: 0,
                    ),
                  ]
                : null),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: switch (style) {
                AppDesignStyle.evenKeel =>
                  DesignTokens.evenKeelSky.withValues(alpha: 0.35),
                AppDesignStyle.stompboxGig => DesignTokens.stompboxYellow,
                AppDesignStyle.bisqueDrip => DesignTokens.bisquePersimmon,
                AppDesignStyle.stubClub => StubClubPalette.ink,
                AppDesignStyle.lilacBento => LilacBentoPalette.ink,
                _ => t.accent,
              },
              borderRadius: BorderRadius.circular(isStomp ? 0 : 3),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: (isStub ? StubClubPalette.ink : t.ink)
                    .withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(isStomp ? 0 : 2),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Container(
            width: 12,
            height: 4,
            decoration: BoxDecoration(
              color: (isStub ? StubClubPalette.ink : t.inkSecondary)
                  .withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(isStomp ? 0 : 2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniDock(DesignTokens t) {
    switch (style) {
      case AppDesignStyle.stompboxGig:
        return SizedBox(
          height: 13,
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Container(
                  color: DesignTokens.stompboxInk,
                  alignment: Alignment.center,
                  child: Container(
                    width: 18,
                    height: 3,
                    color: DesignTokens.stompboxYellow,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Container(
                  width: 13,
                  decoration: BoxDecoration(
                    color: t.surface,
                    border:
                        Border.all(color: DesignTokens.stompboxInk, width: 1.4),
                  ),
                ),
              ],
            ],
          ),
        );
      case AppDesignStyle.bisqueDrip:
        return Row(
          children: [
            Expanded(
              child: Container(
                height: 13,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: t.cardStrokeColor, width: 0.7),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Container(
                      width: 18,
                      height: 8,
                      decoration: BoxDecoration(
                        color: t.ctaFill,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    for (var i = 0; i < 3; i++)
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: t.inkSecondary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              width: 13,
              height: 13,
              decoration: const BoxDecoration(
                color: DesignTokens.bisquePersimmon,
                shape: BoxShape.circle,
              ),
            ),
          ],
        );
      case AppDesignStyle.stubClub:
        return Container(
          height: 13,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: StubClubPalette.ink,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Container(
                width: 20,
                height: 8,
                decoration: BoxDecoration(
                  color: StubClubPalette.mustard,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              for (var i = 0; i < 3; i++)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: StubClubPalette.canvas.withValues(alpha: 0.7),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        );
      case AppDesignStyle.lilacBento:
        return Container(
          height: 13,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: LilacBentoPalette.ink,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: LilacBentoPalette.lime,
                  shape: BoxShape.circle,
                ),
              ),
              for (var i = 0; i < 4; i++)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: LilacBentoPalette.cream.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        );
      case AppDesignStyle.native:
      case AppDesignStyle.evenKeel:
        return Container(
          height: 13,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(99),
            border: style == AppDesignStyle.native
                ? Border.all(color: t.rimTop, width: 0.6)
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Container(
                width: 16,
                height: 7,
                decoration: BoxDecoration(
                  color: style == AppDesignStyle.native ? t.well : t.accentWash,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              for (var i = 0; i < 3; i++)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.inkTertiary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        );
      case AppDesignStyle.classic:
        return Container(
          height: 12,
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(top: BorderSide(color: t.hairline, width: 0.8)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Container(width: 12, height: 4, color: t.ink),
              for (var i = 0; i < 3; i++)
                Container(width: 8, height: 4, color: t.hairline),
            ],
          ),
        );
    }
  }
}

class _MiniStubTicketPainter extends CustomPainter {
  const _MiniStubTicketPainter({
    required this.fill,
    required this.stroke,
  });

  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildStubTicketPath(
      size,
      radius: 7,
      notchRadius: 4,
      stubWidth: 26,
    );
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final x = size.width - 26;
    final p = Paint()
      ..color = StubClubPalette.canvas.withValues(alpha: 0.55)
      ..strokeWidth = 1.0;
    var y = 6.0;
    while (y < size.height - 6) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, math.min(y + 2.5, size.height - 6)),
        p,
      );
      y += 5.0;
    }
  }

  @override
  bool shouldRepaint(covariant _MiniStubTicketPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.stroke != stroke;
}
