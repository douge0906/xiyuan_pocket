import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';

/// Stub Club 纸拼票根调色与文字反色配对表（严格对齐 `docs/design/styles/stub-club.md`）。
///
/// 配对法则：
///   · 报刊纸白 (`#F3ECDD`) 用于 Tomato / Cobalt / Moss
///   · 深墨 (`#1D1A16`) 用于 Mustard / Pink
class StubClubPalette {
  StubClubPalette._();

  static const Color canvas = DesignTokens.stubCanvas;
  static const Color canvasDeep = DesignTokens.stubCanvasDeep;
  static const Color ink = DesignTokens.stubInk;
  static const Color secondary = DesignTokens.stubSecondary;
  static const Color tomato = DesignTokens.stubTomato;
  static const Color mustard = DesignTokens.stubMustard;
  static const Color cobalt = DesignTokens.stubCobalt;
  static const Color moss = DesignTokens.stubMoss;
  static const Color pink = DesignTokens.stubPink;

  static const List<({Color fill, Color onFill})> ticketSwatches = [
    (fill: tomato, onFill: canvas),
    (fill: mustard, onFill: ink),
    (fill: cobalt, onFill: canvas),
    (fill: moss, onFill: canvas),
    (fill: pink, onFill: ink),
  ];

  static ({Color fill, Color onFill}) swatchOf(int index) =>
      ticketSwatches[index.abs() % ticketSwatches.length];
}

/// 生成带上下半圆打孔缺口的票根轮廓路径（14pt 圆角 + 9pt 半圆缺口）。
Path buildStubTicketPath(
  Size size, {
  double radius = 14.0,
  double notchRadius = 9.0,
  double stubWidth = 84.0,
}) {
  final w = size.width;
  final h = size.height;
  final r = math.min(radius, math.min(w, h) / 2);
  final hasStub = stubWidth > 0 && w > stubWidth + r * 2 + notchRadius * 2;
  final tearX = w - stubWidth;

  if (!hasStub) {
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(r)),
      );
  }

  final nr = math.min(notchRadius, h * 0.22);
  final path = Path()
    ..moveTo(r, 0)
    // 上边走到打孔缺口左侧
    ..lineTo(tearX - nr, 0)
    // 顶部半圆向内打孔（pi -> 0，顺时针向下凹）
    ..arcToPoint(
      Offset(tearX + nr, 0),
      radius: Radius.circular(nr),
      clockwise: false,
    )
    ..lineTo(w - r, 0)
    ..quadraticBezierTo(w, 0, w, r)
    ..lineTo(w, h - r)
    ..quadraticBezierTo(w, h, w - r, h)
    // 下边走到打孔缺口右侧
    ..lineTo(tearX + nr, h)
    // 底部半圆向内打孔
    ..arcToPoint(
      Offset(tearX - nr, h),
      radius: Radius.circular(nr),
      clockwise: false,
    )
    ..lineTo(r, h)
    ..quadraticBezierTo(0, h, 0, h - r)
    ..lineTo(0, r)
    ..quadraticBezierTo(0, 0, r, 0)
    ..close();

  return path;
}

/// Stub Club 招牌打孔票根卡：
///   平涂票色 + 1.5pt 锐墨描边 + 上下 9pt 半圆打孔 + 虚线撕票线 + 右侧票根存根（ADMIT / 数字 / 条形码）。
///   严禁投影、渐变与模糊。
class StubTicketCard extends StatelessWidget {
  const StubTicketCard({
    super.key,
    required this.child,
    this.fillColor,
    this.foregroundColor,
    this.stubTopLabel = 'ADMIT',
    this.stubValue = '01',
    this.stubBottomLabel = 'TODAY',
    this.stubWidth = 84,
    this.angleDegrees = 0,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 14, 14),
    this.margin,
    this.showStub = true,
  });

  final Widget child;
  final Color? fillColor;
  final Color? foregroundColor;
  final String stubTopLabel;
  final String stubValue;
  final String stubBottomLabel;
  final double stubWidth;
  final double angleDegrees;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final bool showStub;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fill = fillColor ?? t.surface;
    final fg =
        foregroundColor ?? (fillColor == null ? t.ink : _contrastFor(fill));
    final stroke = t.cardStrokeColor;

    Widget ticket = CustomPaint(
      painter: _StubTicketPainter(
        fillColor: fill,
        strokeColor: stroke,
        tearColor: fg.withValues(alpha: 0.45),
        stubWidth: showStub ? stubWidth : 0,
      ),
      child: showStub
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(padding: padding, child: child),
                  ),
                  SizedBox(
                    width: stubWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            stubTopLabel.toUpperCase(),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                              color: fg.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            stubValue,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                              color: fg,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            stubBottomLabel.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: fg.withValues(alpha: 0.72),
                            ),
                          ),
                          const SizedBox(height: 6),
                          _StubBarcode(color: fg.withValues(alpha: 0.78)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Padding(padding: padding, child: child),
    );

    if (angleDegrees != 0) {
      ticket = Transform.rotate(
        angle: angleDegrees * math.pi / 180,
        child: ticket,
      );
    }

    if (margin != null) {
      ticket = Padding(padding: margin!, child: ticket);
    }
    return ticket;
  }

  static Color _contrastFor(Color c) {
    final lum = c.computeLuminance();
    return lum > 0.45 ? StubClubPalette.ink : StubClubPalette.canvas;
  }
}

class _StubTicketPainter extends CustomPainter {
  const _StubTicketPainter({
    required this.fillColor,
    required this.strokeColor,
    required this.tearColor,
    required this.stubWidth,
  });

  final Color fillColor;
  final Color strokeColor;
  final Color tearColor;
  final double stubWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildStubTicketPath(
      size,
      radius: 14,
      notchRadius: 9,
      stubWidth: stubWidth,
    );

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );

    // 垂直撕票虚线（dash 4 / gap 5，上下内缩 13pt 避开打孔缺口）
    if (stubWidth > 0 && size.width > stubWidth + 40) {
      final x = size.width - stubWidth;
      final dashPaint = Paint()
        ..color = tearColor
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      var y = 13.0;
      final endY = size.height - 13.0;
      while (y < endY) {
        final next = math.min(y + 4.0, endY);
        canvas.drawLine(Offset(x, y), Offset(x, next), dashPaint);
        y += 9.0;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StubTicketPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.tearColor != tearColor ||
      oldDelegate.stubWidth != stubWidth;
}

class _StubBarcode extends StatelessWidget {
  const _StubBarcode({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 54,
      height: 12,
      child: CustomPaint(painter: _StubBarcodePainter(color: color)),
    );
  }
}

class _StubBarcodePainter extends CustomPainter {
  const _StubBarcodePainter({required this.color});

  final Color color;

  static const _widths = [
    2.0,
    1.0,
    3.0,
    1.0,
    1.5,
    2.5,
    1.0,
    2.0,
    1.0,
    3.0,
    1.5,
    1.0,
    2.0
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    var x = 0.0;
    for (var i = 0; i < _widths.length && x < size.width; i++) {
      final w = _widths[i];
      if (i.isEven) {
        canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      }
      x += w + 1.6;
    }
  }

  @override
  bool shouldRepaint(covariant _StubBarcodePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Stub Club 章节分割虚线尺：等宽大写眉标 + 点状引线 + 右侧斜体注记。
class StubSectionRule extends StatelessWidget {
  const StubSectionRule({
    super.key,
    required this.eyebrow,
    this.aside,
  });

  final String eyebrow;
  final String? aside;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Text(
          eyebrow.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 2.0,
            color: t.ink,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 2,
            child: CustomPaint(
              painter: _DottedRulePainter(color: t.ink.withValues(alpha: 0.45)),
            ),
          ),
        ),
        if (aside != null) ...[
          const SizedBox(width: 8),
          Text(
            aside!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontStyle: FontStyle.italic,
              color: t.inkSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _DottedRulePainter extends CustomPainter {
  const _DottedRulePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, size.height / 2),
          Offset(math.min(x + 2, size.width), size.height / 2), paint);
      x += 5.0;
    }
  }

  @override
  bool shouldRepaint(covariant _DottedRulePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Stub Club 虚线番茄红圆形印章（规范第 4 节：2pt 番茄红虚线圈 + 斜体大字 + 旋转）。
class StubStampBadge extends StatelessWidget {
  const StubStampBadge({
    super.key,
    required this.value,
    required this.caption,
    this.size = 58,
    this.angleDegrees = -8,
  });

  final String value;
  final String caption;
  final double size;
  final double angleDegrees;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angleDegrees * math.pi / 180,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter:
              const _StubDashedCirclePainter(color: StubClubPalette.tomato),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: size * 0.32,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    height: 1.0,
                    color: StubClubPalette.tomato,
                  ),
                ),
                Text(
                  caption.toUpperCase(),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: StubClubPalette.tomato,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StubDashedCirclePainter extends CustomPainter {
  const _StubDashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2 - 2;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: r,
    );
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    const count = 20;
    const step = (math.pi * 2) / count;
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, i * step, step * 0.52, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant _StubDashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Stub Club 悬浮纯墨纸板底栏（仅在切回底部栏模式时渲染）：
///   22pt 圆角深墨块，选中项为芥末黄胶囊 + 单行加粗标题，未选中为 70% 纸白图标。
class StubClubDock extends StatelessWidget {
  const StubClubDock({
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
    const slabBg = StubClubPalette.ink;
    const activeBg = StubClubPalette.mustard;
    const activeFg = StubClubPalette.ink;
    final idleFg = StubClubPalette.canvas.withValues(alpha: 0.70);

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 10),
        child: Container(
          height: 58,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: slabBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: StubClubPalette.canvas.withValues(alpha: 0.16),
                width: 1),
          ),
          child: Row(
            children: [
              for (final p in visible)
                Expanded(
                  flex: p == current ? 2 : 1,
                  child: Semantics(
                      button: true,
                      selected: p == current,
                      label: S.t('nav_${p.id}'),
                      excludeSemantics: true,
                      onTap: () => onSelect(p),
                      child: GestureDetector(
                        onTap: () => onSelect(p),
                        behavior: HitTestBehavior.opaque,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            color: p == current ? activeBg : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Center(
                            child: p == current
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(p.activeIcon,
                                          size: 18, color: activeFg),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          S.t('nav_${p.id}'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: activeFg,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Icon(p.icon, size: 21, color: idleFg),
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
