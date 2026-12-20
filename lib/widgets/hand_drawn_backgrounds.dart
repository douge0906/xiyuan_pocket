import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/storage_service.dart';
import '../theme/app_theme.dart';

/// 手绘简约风格全局背景（实验性，2026-11-04）。
///
/// 设计约束（改之前先读）：
///  1. **不引入任何图片资源**，全部用 [CustomPainter] 现画 —— 一套底图就是
///     几 KB 代码，不占包体、不依赖网络、任意屏幕密度都清晰。
///  2. **只画线 / 点，从不填充底色**。底色始终由主题的
///     `scaffoldBackgroundColor` 决定，所以明暗切换、用户自定义背景色、
///     圆角、字体全部不受影响。
///  3. 线条是**低对比纹理**：浅色 `#000000` alpha 0.03~0.06，深色
///     `#FFFFFF` alpha 0.025~0.05，线宽 1.0~1.2。目标是「一打眼是纸，
///     看内容时完全忽略它」。
///
/// 纸纹画在 Scaffold 底色和页面内容之间。它与普通底色可以共存，
/// 课表选择独立背景后则由课表接管底图。
enum HandDrawnBackground {
  none('none', '不启用'),
  ruled('ruled', '横线笔记'),
  dots('dots', '点阵纸'),
  grid('grid', '方格本'),
  diagonal('diagonal', '斜纹纸'),
  kitten('kitten', '猫咪鱼骨'),
  daisies('daisies', '小雏菊'),
  clouds('clouds', '云朵星光'),
  paws('paws', '猫爪脚印'),
  berries('berries', '草莓小铺');

  const HandDrawnBackground(this.id, this.label);

  /// 持久化用的稳定标识。**不要改**：改了老用户的选择会静默丢回 none。
  final String id;

  /// 设置页里显示的中文名。
  final String label;

  static HandDrawnBackground fromId(String? id) {
    for (final k in HandDrawnBackground.values) {
      if (k.id == id) return k;
    }
    return HandDrawnBackground.none;
  }

  /// 是否真的是一套手绘纸纹（[none] 为 false）。
  bool get isHandDrawn => this != HandDrawnBackground.none;
}

/// 运行期唯一真相源：当前选中的手绘背景。
///
/// 持久化在 [StorageService]（键 `hand_drawn_background_v1`），
/// 这里只负责「改完立刻全 App 生效」（设置页点一下不用重启）。
final ValueNotifier<HandDrawnBackground> handDrawnBackgroundNotifier =
    ValueNotifier<HandDrawnBackground>(HandDrawnBackground.none);

/// 启动时恢复（在 `main()` 的 `loadAppearance()` 里 await，保证首帧就是对的）。
Future<void> restoreHandDrawnBackground([SharedPreferences? prefsIn]) async {
  final id = await StorageService.loadHandDrawnBackground(prefsIn);
  handDrawnBackgroundNotifier.value = HandDrawnBackground.fromId(id);
}

/// 用户切换：先改内存（立即生效），再落盘。
Future<void> changeHandDrawnBackground(HandDrawnBackground kind) async {
  handDrawnBackgroundNotifier.value = kind;
  await StorageService.saveHandDrawnBackground(kind.id);
}

/// 只刷新纸纹这一层，选择、关闭或恢复纸纹都不会重新挂载页面。
class HandDrawnBackgroundLayer extends StatelessWidget {
  const HandDrawnBackgroundLayer({super.key, required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HandDrawnBackground>(
      valueListenable: handDrawnBackgroundNotifier,
      builder: (_, kind, __) => kind.isHandDrawn
          ? RepaintBoundary(
              child: CustomPaint(
                painter: HandDrawnBackgroundPainter(kind: kind, isDark: isDark),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// 设置页弹窗里的 72 高缩略预览：用的是**同一个 painter**，
/// 所见即所得（不会出现「预览好看、用上去不一样」）。
class HandDrawnBackgroundPreview extends StatelessWidget {
  const HandDrawnBackgroundPreview({
    super.key,
    required this.kind,
    required this.isDark,
  });

  final HandDrawnBackground kind;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    // 预览底色固定「纸白 / 纸黑」：它代表纸张本身，不跟随卡片色，
    // 否则在深色卡片上看到一块灰底，反而看不出这套纸纹长什么样。
    return ColoredBox(
      color: isDark ? AppTheme.surfaceDark : AppTheme.backgroundColor,
      child: CustomPaint(
        painter: HandDrawnBackgroundPainter(kind: kind, isDark: isDark),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// 九套纸纹 + 一笔不画（[HandDrawnBackground.none]）的画笔。
///
/// 全程确定性绘制（不用 `Random()`，用固定种子的线性同余），
/// 所以同一套背景每次画出来完全一样，不会「切个页面纸纹就变了」。
class HandDrawnBackgroundPainter extends CustomPainter {
  HandDrawnBackgroundPainter({required this.kind, required this.isDark});

  final HandDrawnBackground kind;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (!kind.isHandDrawn || size.width <= 0 || size.height <= 0) return;
    switch (kind) {
      case HandDrawnBackground.none:
        return;
      case HandDrawnBackground.ruled:
        _paintRuled(canvas, size);
      case HandDrawnBackground.dots:
        _paintDots(canvas, size);
      case HandDrawnBackground.grid:
        _paintGrid(canvas, size);
      case HandDrawnBackground.diagonal:
        _paintDiagonal(canvas, size);
      case HandDrawnBackground.kitten:
      case HandDrawnBackground.daisies:
      case HandDrawnBackground.clouds:
      case HandDrawnBackground.paws:
      case HandDrawnBackground.berries:
        _motifs(canvas, size);
    }
  }

  /// 明暗两套 alpha（浅色 0.03~0.06 / 深色 0.025~0.05）。
  double _alpha(double light, double dark) => isDark ? dark : light;

  Paint _stroke(double alpha, {double width = 1.2, Color? color}) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true
    ..color = (color ?? (isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000)))
        .withValues(alpha: alpha);

  // ---------------- 1. 横线笔记纸：淡蓝横线 + 左侧装订边 ----------------
  void _paintRuled(Canvas canvas, Size size) {
    final line = _stroke(
      _alpha(0.055, 0.04),
      width: 1.0,
      color: isDark ? const Color(0xFFBFDBFE) : const Color(0xFF3B82F6),
    );
    const gap = 28.0;
    for (double y = gap; y < size.height; y += gap) {
      // 两段极浅的贝塞尔 → 线不是尺子画出来的直线，有手绘的轻微起伏。
      final path = Path()..moveTo(0, y);
      path.quadraticBezierTo(size.width * 0.34, y + 1.1, size.width * 0.67, y - 0.5);
      path.quadraticBezierTo(size.width * 0.86, y + 0.9, size.width, y + 0.2);
      canvas.drawPath(path, line);
    }
    // 装订边：一道更淡的竖线，读起来才像「本子」而不是「表格」。
    final margin = _stroke(
      _alpha(0.03, 0.025),
      width: 1.0,
      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFF87171),
    );
    canvas.drawLine(const Offset(34, 0), Offset(34, size.height), margin);
  }

  // ---------------- 2. 点阵纸 ----------------
  void _paintDots(Canvas canvas, Size size) {
    final dot = _stroke(_alpha(0.06, 0.045), width: 2.0)
      ..style = PaintingStyle.fill;
    const gap = 26.0;
    for (double y = gap * 0.5; y < size.height; y += gap) {
      for (double x = gap * 0.5; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.15, dot);
      }
    }
  }

  // ---------------- 3. 方格本 ----------------
  void _paintGrid(Canvas canvas, Size size) {
    final line = _stroke(_alpha(0.045, 0.035), width: 1.0);
    const gap = 26.0;
    for (double y = gap; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    for (double x = gap; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
  }

  // ---------------- 4. 斜纹纸 ----------------
  void _paintDiagonal(Canvas canvas, Size size) {
    final line = _stroke(_alpha(0.03, 0.025), width: 1.0);
    const gap = 18.0;
    for (double x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
    }
  }

  // 错行重复的铅笔花纹。每次只构造一组主图和点缀，复用路径。
  void _motifs(Canvas canvas, Size size) {
    final (day, night) = switch (kind) {
      HandDrawnBackground.kitten => (0xff865336, 0xfffed7ac),
      HandDrawnBackground.daisies => (0xff96701f, 0xffffdb79),
      HandDrawnBackground.paws => (0xff9161bb, 0xffddbbfe),
      HandDrawnBackground.berries => (0xffd14467, 0xffff96b1),
      _ => (0xff4673ba, 0xff97caff),
    };
    final ink = _stroke(_alpha(.20, .17),
        width: 1.3, color: Color(isDark ? night : day))
      ..strokeJoin = StrokeJoin.round;
    final mark = Path();
    final detail = Path();
    final accent = Path()
      ..moveTo(0, -5)
      ..quadraticBezierTo(1, -1, 4.5, 0)
      ..quadraticBezierTo(1, 1, 0, 5)
      ..quadraticBezierTo(-1, 1, -4.5, 0)
      ..quadraticBezierTo(-1, -1, 0, -5)
      ..close();
    void dot(double x, double y, double r) =>
        detail.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    switch (kind) {
      case HandDrawnBackground.kitten:
        mark
          ..moveTo(-10, -1)
          ..lineTo(-9, -10)
          ..lineTo(-3, -6)
          ..quadraticBezierTo(0, -7, 4, -6)
          ..lineTo(10, -10)
          ..lineTo(10, 0)
          ..cubicTo(14, 12, -14, 12, -10, -1)
          ..close()
          ..moveTo(-2, 2)
          ..quadraticBezierTo(-1, 4, 0, 2)
          ..quadraticBezierTo(1, 4, 2, 2)
          ..moveTo(-8, 1)
          ..lineTo(-13, 0)
          ..moveTo(8, 1)
          ..lineTo(13, 0)
          ..moveTo(-8, 3)
          ..lineTo(-13, 4)
          ..moveTo(8, 3)
          ..lineTo(13, 4);
        dot(-4, 0, .95);
        dot(4, 0, .95);
        accent
          ..reset()
          ..moveTo(-6, 0)
          ..lineTo(4, 0)
          ..lineTo(7, -3)
          ..lineTo(7, 3)
          ..lineTo(4, 0)
          ..moveTo(-2, -3)
          ..lineTo(-2, 3)
          ..moveTo(1, -2)
          ..lineTo(1, 2)
          ..addOval(const Rect.fromLTWH(-10, -2.8, 5.5, 5.6));
      case HandDrawnBackground.daisies:
        final petal = Path()
          ..moveTo(-2, -3)
          ..cubicTo(-6, -14, 6, -14, 2, -3);
        for (var i = 0; i < 7; i++) {
          mark.addPath(petal, Offset.zero,
              matrix4: Matrix4.rotationZ(i * 6.283185 / 7).storage);
        }
        mark.addOval(const Rect.fromLTWH(-3.2, -3.2, 6.4, 6.4));
        dot(0, 0, 1.3);
        accent
          ..reset()
          ..moveTo(-5, 3)
          ..quadraticBezierTo(-4, -4, 5, -4)
          ..quadraticBezierTo(4, 4, -5, 3)
          ..lineTo(0, 0);
      case HandDrawnBackground.clouds:
        mark
          ..moveTo(-8, 6)
          ..cubicTo(-16, 5, -14, -4, -8, -3)
          ..cubicTo(-6, -13, 5, -12, 7, -4)
          ..cubicTo(14, -6, 16, 6, 8, 6)
          ..close()
          ..moveTo(-2, 2)
          ..quadraticBezierTo(0, 4, 2, 2);
        dot(-4, 0, .9);
        dot(4, 0, .9);
      case HandDrawnBackground.paws:
        mark
          ..moveTo(-7, 5)
          ..cubicTo(-6, 1, -2, -4, 1, -2)
          ..cubicTo(8, 1, 10, 12, 3, 9)
          ..quadraticBezierTo(0, 7, -3, 9)
          ..quadraticBezierTo(-9, 11, -7, 5);
        for (final p in [
          const Offset(-9, -2),
          const Offset(-3.4, -7),
          const Offset(3.4, -7),
          const Offset(9, -2)
        ]) {
          mark.addOval(Rect.fromCenter(center: p, width: 4.5, height: 6));
        }
      case HandDrawnBackground.berries:
        mark
          ..moveTo(-6, -6)
          ..cubicTo(-16, -4, -5, 11, 0, 11)
          ..cubicTo(6, 11, 15, -6, 5, -6)
          ..close()
          ..moveTo(-6, -6)
          ..lineTo(-8, -10)
          ..lineTo(-2, -8)
          ..lineTo(0, -12)
          ..lineTo(2, -8)
          ..lineTo(7, -10)
          ..lineTo(5, -6);
        for (final x in [-4.0, 0.0, 4.0]) {
          dot(x, -1, .85);
        }
        dot(-2, 4, .85);
        dot(2, 4, .85);
        accent
          ..reset()
          ..moveTo(0, 5)
          ..cubicTo(-13, -4, -2, -7, 0, -2)
          ..cubicTo(2, -7, 13, -4, 0, 5);
      default:
        return;
    }
    final fill = Paint()..color = ink.color;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (int row = 0; row * 46 < size.height + 12; row++) {
      for (int col = 0; col * 68 < size.width + 24; col++) {
        canvas.save();
        canvas.translate(col * 68.0 + (row.isEven ? 16 : 50), row * 46.0 + 16);
        canvas.rotate((row + col).isEven ? -.18 : .15);
        canvas.drawPath(mark, ink);
        canvas.drawPath(detail, fill);
        canvas.translate(35, 7);
        canvas.drawPath(accent, ink);
        canvas.restore();
      }
    }
    canvas.restore();
  }

  /// 🔴 不要写成恒 `true`：纸纹是静态纹理，恒 true 会让它跟着每一帧
  /// （滚动、动画、键盘弹起）整屏重绘 4000+ 个点。
  @override
  bool shouldRepaint(covariant HandDrawnBackgroundPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.isDark != isDark;
}
