import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';

/// Lilac Bento 丁香便当盒平涂色块表（严格对齐 `docs/design/styles/lilac-bento.md`）。
class LilacBentoPalette {
  LilacBentoPalette._();

  static const Color canvas = DesignTokens.lilacCanvas;
  static const Color cream = DesignTokens.lilacSurface;
  static const Color ink = DesignTokens.lilacInk;
  static const Color tomato = DesignTokens.lilacTomato;
  static const Color peach = DesignTokens.lilacPeach;
  static const Color lime = DesignTokens.lilacLime;
  static const Color lilac = DesignTokens.lilacPurple;
  static const Color sky = DesignTokens.lilacSky;

  /// 同屏色块轮换表（保证不会相邻两块同为番茄红）。
  static const List<Color> tileCycle = [
    cream,
    lime,
    lilac,
    sky,
    cream,
    peach,
  ];

  static Color tileColorOf(int index, {required bool isDark}) {
    if (isDark) {
      const darkCycle = [
        Color(0xFF201A34),
        Color(0xFF282240),
        Color(0xFF241D3D),
        Color(0xFF1F233D),
      ];
      return darkCycle[index.abs() % darkCycle.length];
    }
    return tileCycle[index.abs() % tileCycle.length];
  }

  /// 规范对比度法则：大字（≥14pt 加粗）在番茄红上用奶油白，小标签在番茄红上用近黑墨色；其余浅砖均用墨色。
  static Color onTile(Color fill, {bool largeText = true}) {
    if (fill == tomato) return largeText ? cream : ink;
    return fill.computeLuminance() > 0.35 ? ink : cream;
  }
}

/// Lilac Bento 便当砖块：
///   26pt/22pt 圆角 + 2.5pt 墨框 + `(4, 5)` 零模糊实黑硬影。
///   支持可交互按压：按下时沿 `(4, 5)` 直接压进阴影（零透明度变化），贴合规范第 6 节。
class LilacBentoBrick extends StatefulWidget {
  const LilacBentoBrick({
    super.key,
    required this.child,
    this.color,
    this.radius = 26,
    this.padding,
    this.margin,
    this.onTap,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final Color? color;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Clip clipBehavior;

  @override
  State<LilacBentoBrick> createState() => _LilacBentoBrickState();
}

class _LilacBentoBrickState extends State<LilacBentoBrick> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final borderColor = t.cardStrokeColor;
    final shadowColor =
        t.isDark ? const Color(0xFF07050E) : LilacBentoPalette.ink;
    final dx = _pressed ? 4.0 : 0.0;
    final dy = _pressed ? 5.0 : 0.0;

    final baseMargin =
        widget.margin?.resolve(Directionality.of(context)) ?? EdgeInsets.zero;

    Widget box = Padding(
      padding: EdgeInsets.fromLTRB(
        baseMargin.left,
        baseMargin.top,
        baseMargin.right + 4,
        baseMargin.bottom + 5,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(dx, dy, 0),
        decoration: BoxDecoration(
          color: widget.color ?? t.surface,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: borderColor, width: 2.5),
          boxShadow: _pressed
              ? const []
              : [
                  BoxShadow(
                    color: shadowColor,
                    offset: const Offset(4, 5),
                    blurRadius: 0,
                    spreadRadius: 0,
                  ),
                ],
        ),
        clipBehavior: widget.clipBehavior,
        padding: widget.padding,
        child: widget.child,
      ),
    );

    if (widget.onTap != null) {
      box = GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap?.call();
        },
        onTapCancel: () => setState(() => _pressed = false),
        behavior: HitTestBehavior.opaque,
        child: box,
      );
    }
    return box;
  }
}

/// Lilac Bento 墨框胶囊贴片（规范第 4 节：30pt 高、2pt 墨描边、零阴影）。
class LilacBentoPill extends StatelessWidget {
  const LilacBentoPill({
    super.key,
    required this.label,
    this.icon,
    this.fillColor = LilacBentoPalette.lime,
    this.height = 28,
  });

  final String label;
  final IconData? icon;
  final Color fillColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fg = LilacBentoPalette.onTile(fillColor, largeText: false);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: LilacBentoPalette.ink, width: 2.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                      color: fg,
                    ),
                  ))),
        ],
      ),
    );
  }
}

/// Lilac Bento 粗墨圆环进度仪表（规范第 4 节：9pt 圆头粗墨弧 + 15% 墨色轨道）。
class LilacBentoRing extends StatelessWidget {
  const LilacBentoRing({
    super.key,
    required this.progress,
    required this.label,
    this.size = 64,
    this.strokeWidth = 7.5,
    this.inkColor = LilacBentoPalette.ink,
  });

  final double progress;
  final String label;
  final double size;
  final double strokeWidth;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _LilacRingPainter(
          progress: progress.clamp(0.0, 1.0),
          strokeWidth: strokeWidth,
          inkColor: inkColor,
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: size * 0.25,
              fontWeight: FontWeight.w900,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: inkColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _LilacRingPainter extends CustomPainter {
  const _LilacRingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.inkColor,
  });

  final double progress;
  final double strokeWidth;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (math.min(size.width, size.height) - strokeWidth) / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: r);

    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = inkColor.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress > 0.005) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        Paint()
          ..color = inkColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LilacRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Lilac Bento 底部悬浮深墨胶囊导航（仅在切回底部栏模式时渲染）：
///   62pt 纯墨胶囊（无描边无阴影），选中项为 46pt 柠檬绿圆盘 + 墨色图标，未选中为 75% 奶油白图标。
class LilacBentoDock extends StatelessWidget {
  const LilacBentoDock({
    super.key,
    required this.visible,
    required this.current,
    required this.onSelect,
  });

  final List<NavPage> visible;
  final NavPage current;
  final ValueChanged<NavPage> onSelect;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final idleFg = LilacBentoPalette.cream.withValues(alpha: 0.75);

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, bottomInset + 10),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: LilacBentoPalette.ink,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final p in visible)
                Expanded(
                  child: Semantics(
                      button: true,
                      selected: p == current,
                      label: S.t('nav_${p.id}'),
                      excludeSemantics: true,
                      onTap: () => onSelect(p),
                      child: GestureDetector(
                        onTap: () => onSelect(p),
                        behavior: HitTestBehavior.opaque,
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutBack,
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: p == current
                                  ? LilacBentoPalette.lime
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              p == current ? p.activeIcon : p.icon,
                              size: 21,
                              color:
                                  p == current ? LilacBentoPalette.ink : idleFg,
                            ),
                          ),
                        ),
                      )),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
