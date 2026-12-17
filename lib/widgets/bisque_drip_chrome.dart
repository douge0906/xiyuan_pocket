import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';

/// Bisque Drip 陶瓷釉色三段色带（浅釉 → 主釉 → 垂滴聚釉 + 对应高对比文字色）。
///
/// 严格对齐 `docs/design/styles/bisque-drip.md` 第 2 节：
///   · Cream 文字用于深釉：Cobalt / Tenmoku / Plum / Persimmon
///   · Ink 文字用于浅釉：Celadon / Honey / Matcha
@immutable
class BisqueGlaze {
  const BisqueGlaze({
    required this.name,
    required this.lite,
    required this.base,
    required this.deep,
    required this.onGlaze,
  });

  final String name;
  final Color lite;
  final Color base;
  final Color deep;
  final Color onGlaze;

  static const BisqueGlaze cobalt = BisqueGlaze(
    name: 'cobalt',
    lite: Color(0xFF4668AE),
    base: Color(0xFF2D4B88),
    deep: Color(0xFF1A2F5E),
    onGlaze: DesignTokens.bisqueCream,
  );

  static const BisqueGlaze tenmoku = BisqueGlaze(
    name: 'tenmoku',
    lite: Color(0xFF7B4530),
    base: Color(0xFF57301F),
    deep: Color(0xFF2E170D),
    onGlaze: DesignTokens.bisqueCream,
  );

  static const BisqueGlaze celadon = BisqueGlaze(
    name: 'celadon',
    lite: Color(0xFFA9CDB8),
    base: Color(0xFF86B29B),
    deep: Color(0xFF5C8C76),
    onGlaze: DesignTokens.bisqueInk,
  );

  static const BisqueGlaze persimmon = BisqueGlaze(
    name: 'persimmon',
    lite: Color(0xFFE5854A),
    base: Color(0xFFCC6328),
    deep: Color(0xFFA5481A),
    onGlaze: DesignTokens.bisqueCream,
  );

  static const BisqueGlaze plum = BisqueGlaze(
    name: 'plum',
    lite: Color(0xFF9A4861),
    base: Color(0xFF7A2E46),
    deep: Color(0xFF521A2D),
    onGlaze: DesignTokens.bisqueCream,
  );

  static const BisqueGlaze honey = BisqueGlaze(
    name: 'honey',
    lite: Color(0xFFEBC267),
    base: Color(0xFFD9A441),
    deep: Color(0xFFB07C22),
    onGlaze: DesignTokens.bisqueInk,
  );

  static const BisqueGlaze matcha = BisqueGlaze(
    name: 'matcha',
    lite: Color(0xFFA9BC62),
    base: Color(0xFF8A9F45),
    deep: Color(0xFF62752A),
    onGlaze: DesignTokens.bisqueInk,
  );

  static const List<BisqueGlaze> all = [
    cobalt,
    celadon,
    persimmon,
    honey,
    tenmoku,
    matcha,
    plum,
  ];

  static BisqueGlaze ofIndex(int index) => all[index.abs() % all.length];
}

/// Bisque Drip 素陶斑点画布绘制器：在 `#E7DCCB`（深色 `#1F1915`）上绘制确定性铁矿斑点。
///
/// 挂在 `RepaintBoundary` 内，零每帧重绘开销。
class BisqueSpeckleBackdropPainter extends CustomPainter {
  const BisqueSpeckleBackdropPainter({
    required this.isDark,
    this.scenic = false,
  });

  final bool isDark;
  final bool scenic;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = isDark ? const Color(0xFF1F1915) : DesignTokens.bisqueCanvas;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    // 柔和窑温微暗角（仅极轻微，不引入冷灰或渐变感）
    final speckBase =
        isDark ? const Color(0xFFC9B9A2) : DesignTokens.bisqueSpeck;

    final paint = Paint()..style = PaintingStyle.fill;
    // 确定性伪随机铁斑点：按视口面积自适配密度，保持手作素陶肌理
    final count = ((size.width * size.height) / 1450).round().clamp(90, 340);
    var seed = 0x5B46321D;
    double nextRand() {
      seed = (seed * 1664525 + 1013904223) & 0x7FFFFFFF;
      return seed / 0x7FFFFFFF;
    }

    for (var i = 0; i < count; i++) {
      final x = nextRand() * size.width;
      final y = nextRand() * size.height;
      final r = 0.55 + nextRand() * 1.15;
      final alpha =
          (isDark ? 0.06 : 0.08) + nextRand() * (isDark ? 0.14 : 0.18);
      paint.color = speckBase.withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), r, paint);
    }

    // Scenic 屏顶部补一层极淡的暖陶晕，呼应顶部浇釉
    if (scenic) {
      final topHalo = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            (isDark ? const Color(0xFF2D4B88) : DesignTokens.bisqueClayDeep)
                .withValues(alpha: isDark ? 0.12 : 0.24),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, 160));
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 160), topHalo);
    }
  }

  @override
  bool shouldRepaint(covariant BisqueSpeckleBackdropPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.scenic != scenic;
}

/// 单条釉滴定义（规范第 4 节：xFraction、width、length）。
@immutable
class BisqueDripSpec {
  const BisqueDripSpec({
    required this.xFraction,
    required this.width,
    required this.length,
  });

  final double xFraction;
  final double width;
  final double length;
}

/// 顶沿陶瓷釉汁垂滴绘制器：
///   顶部实釉带 + 多条粗细长短不一的圆头垂滴 + 凹形液面圆角过渡 + 聚釉投影 + 白色高光条。
class BisqueGlazePourPainter extends CustomPainter {
  const BisqueGlazePourPainter({
    required this.glaze,
    required this.bandHeight,
    required this.drips,
    this.fillet = 7.0,
    this.showGloss = true,
  });

  final BisqueGlaze glaze;
  final double bandHeight;
  final List<BisqueDripSpec> drips;
  final double fillet;
  final bool showGloss;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final w = size.width;
    final band = bandHeight.clamp(0.0, size.height);

    // 按 xFraction 排序，过滤相邻间距过近的重叠垂滴
    final sorted = List<BisqueDripSpec>.from(drips)
      ..sort((a, b) => a.xFraction.compareTo(b.xFraction));

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, band);

    // 从右到左沿底边走出每条垂滴（凹形圆角 → 直边 → 半圆底端 → 直边 → 凹形圆角）
    var cursorX = w;
    final drawnDrips = <({double cx, double halfW, double len})>[];

    for (var i = sorted.length - 1; i >= 0; i--) {
      final d = sorted[i];
      final cx = (d.xFraction * w).clamp(d.width * 0.65, w - d.width * 0.65);
      final halfW = (d.width / 2).clamp(4.0, 22.0);
      final maxLen = (size.height - band - 2).clamp(4.0, 180.0);
      final len = d.length.clamp(halfW + 2, maxLen);
      final f = math.min(fillet, halfW * 0.85);
      final rightStart = cx + halfW + f;
      final leftEnd = cx - halfW - f;

      if (rightStart > cursorX - 1) continue;
      if (leftEnd < 1) continue;

      drawnDrips.add((cx: cx, halfW: halfW, len: len));

      // 水平带走到垂滴右肩
      path.lineTo(rightStart, band);
      // 右凹液面过渡
      path.quadraticBezierTo(cx + halfW, band, cx + halfW, band + f);
      // 右直边到半圆起点
      final tipCenterY = band + len - halfW;
      if (tipCenterY > band + f) {
        path.lineTo(cx + halfW, tipCenterY);
      }
      // 圆润半圆垂滴底端（0 -> pi）
      path.arcTo(
        Rect.fromCircle(
          center: Offset(cx, math.max(tipCenterY, band + f)),
          radius: halfW,
        ),
        0,
        math.pi,
        false,
      );
      // 左直边回升到凹液面
      if (tipCenterY > band + f) {
        path.lineTo(cx - halfW, band + f);
      }
      // 左凹液面过渡回釉带底边
      path.quadraticBezierTo(cx - halfW, band, leftEnd, band);
      cursorX = leftEnd;
    }

    path
      ..lineTo(0, band)
      ..close();

    final maxDripBottom = drawnDrips.isEmpty
        ? band
        : drawnDrips.map((e) => band + e.len).reduce((a, b) => a > b ? a : b);

    // 1. 垂滴聚釉微暖投影（deep 38% / r4 / y3）
    canvas.save();
    canvas.translate(0, 3);
    canvas.drawPath(
      path,
      Paint()
        ..color = glaze.deep.withValues(alpha: 0.36)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();

    // 2. 釉汁主体三段渐变（浅釉 → 主釉 → 垂滴聚釉）
    final glazePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [glaze.lite, glaze.base, glaze.deep],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, math.max(maxDripBottom, 1)));
    canvas.drawPath(path, glazePaint);

    // 3. 每条垂滴靠近末端的白色陶瓷釉面高光条（34% 白，宽度 15%）
    if (showGloss) {
      final glossPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.34)
        ..style = PaintingStyle.fill;
      for (final d in drawnDrips) {
        final gw = (d.halfW * 2 * 0.16).clamp(1.6, 3.6);
        final gh = (d.len * 0.34).clamp(6.0, 18.0);
        final gx = d.cx - d.halfW * 0.44;
        final gy = band + d.len - d.halfW * 0.55 - gh;
        if (gy > band + 1) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(gx, gy, gw, gh),
              Radius.circular(gw),
            ),
            glossPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant BisqueGlazePourPainter oldDelegate) =>
      oldDelegate.glaze != glaze ||
      oldDelegate.bandHeight != bandHeight ||
      oldDelegate.fillet != fillet ||
      oldDelegate.showGloss != showGloss;
}

/// Bisque Drip 素陶卡片外壳：24pt 圆角、0.75pt 陶色细描边、暖陶投影，可选顶部釉汁垂滴带。
class BisqueDripCard extends StatelessWidget {
  const BisqueDripCard({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding,
    this.margin,
    this.color,
    this.glaze,
    this.glazeBandHeight = 0,
    this.drips = const [],
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final BisqueGlaze? glaze;
  final double glazeBandHeight;
  final List<BisqueDripSpec> drips;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasPour = glaze != null && glazeBandHeight > 0;

    return Container(
      margin: margin,
      decoration: t.cardDecoration(
        color: color,
        radius: radius,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: clipBehavior,
        child: hasPour
            ? Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: BisqueGlazePourPainter(
                          glaze: glaze!,
                          bandHeight: glazeBandHeight,
                          drips: drips,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: padding ?? EdgeInsets.zero,
                    child: child,
                  ),
                ],
              )
            : Padding(
                padding: padding ?? EdgeInsets.zero,
                child: child,
              ),
      ),
    );
  }
}

/// Bisque Drip 凹印素陶圆章（规范第 4 节：下方 1.4pt 白色反光唇 + 深陶凹底 + 顶部内阴影 + 可选虚线圈）。
class BisqueStampBadge extends StatelessWidget {
  const BisqueStampBadge({
    super.key,
    required this.value,
    this.caption,
    this.size = 56,
    this.dotted = true,
  });

  final String value;
  final String? caption;
  final double size;
  final bool dotted;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      width: size,
      height: size + 2,
      child: CustomPaint(
        painter: _BisqueStampPainter(
          isDark: t.isDark,
          wellColor: t.well,
          inkColor: t.ink,
          dotted: dotted,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: size * 0.34,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                  letterSpacing: -0.6,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: t.ink,
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 1),
                Text(
                  caption!,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: (size * 0.16).clamp(8.0, 11.0),
                    fontWeight: FontWeight.w700,
                    color: t.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BisqueStampPainter extends CustomPainter {
  const _BisqueStampPainter({
    required this.isDark,
    required this.wellColor,
    required this.inkColor,
    required this.dotted,
  });

  final bool isDark;
  final Color wellColor;
  final Color inkColor;
  final bool dotted;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height - 2) / 2;
    final center = Offset(size.width / 2, r);

    // 1. 下沿 1.4pt 白色陶唇（压印凸起边缘反光）
    canvas.drawCircle(
      Offset(center.dx, center.dy + 1.4),
      r,
      Paint()
        ..color = (isDark ? const Color(0xFFF2EADC) : Colors.white)
            .withValues(alpha: isDark ? 0.14 : 0.65),
    );

    // 2. 深陶压印圆底
    canvas.drawCircle(center, r, Paint()..color = wellColor);

    // 3. 顶部内阴影（模拟向下压入湿陶）
    canvas.save();
    canvas
        .clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: r)));
    canvas.drawCircle(
      Offset(center.dx, center.dy + 2.4),
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..color =
            const Color(0xFF3A2A1C).withValues(alpha: isDark ? 0.65 : 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
    );
    canvas.restore();

    // 4. 可选同心虚线陶印圈（1pt, dash 1.5/4.5）
    if (dotted) {
      final dotR = r - 4.2;
      final circum = 2 * math.pi * dotR;
      final segs = (circum / 6.0).floor().clamp(12, 48);
      final p = Paint()
        ..color = inkColor.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < segs; i++) {
        final a = (i / segs) * math.pi * 2;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: dotR),
          a,
          (1.6 / dotR),
          false,
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BisqueStampPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.wellColor != wellColor ||
      oldDelegate.dotted != dotted;
}

/// Bisque Drip 底部悬浮素陶胶囊导航栏（仅在切回底部栏模式时渲染）。
class BisqueDripDock extends StatelessWidget {
  const BisqueDripDock({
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
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, bottomInset + 10),
        child: Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: t.cardStrokeColor, width: 0.85),
            boxShadow: t.cardShadows,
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
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            color:
                                p == current ? t.ctaFill : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Center(
                            child: p == current
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        p.activeIcon,
                                        size: 19,
                                        color: t.ctaForeground,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          S.t('nav_${p.id}'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: t.ctaForeground,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Icon(
                                    p.icon,
                                    size: 21,
                                    color: t.inkSecondary,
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
