import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 一套手绘线条风格的天气图形。
///
/// Material 里没有「下雨」这种复合图标，东拼西凑的 `grain` / `water_drop`
/// 既不像一套、也看不清。这里统一用 24×24 的坐标系自己画：圆头笔触、
/// 线宽随尺寸自适应，晴/多云/阴/雾/毛毛雨/雨/雪/雷共用同一套轮廓。
class WeatherGlyph extends StatelessWidget {
  const WeatherGlyph({
    super.key,
    required this.code,
    required this.color,
    this.isDay = true,
    this.size = 24,
  });

  final int code;
  final Color color;
  final bool isDay;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (code < 0) return SizedBox.square(dimension: size);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WeatherGlyphPainter(code: code, isDay: isDay, color: color),
      ),
    );
  }
}

class _WeatherGlyphPainter extends CustomPainter {
  _WeatherGlyphPainter({
    required this.code,
    required this.isDay,
    required this.color,
  });

  final int code;
  final bool isDay;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale);
    // 大尺寸时线宽保持不变，否则 100px 的图形会变成一坨。
    final strokeWidth = (size.shortestSide <= 28 ? 1.55 : 2.0) / scale;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final filled = Paint()..color = color.withValues(alpha: .14);
    final solid = Paint()..color = color;

    if (code == 0 || code == 1) {
      if (isDay) {
        _sun(canvas, const Offset(12, 12), 3.9, stroke);
      } else {
        _moon(canvas, solid);
      }
    } else if (code == 2) {
      if (isDay) {
        _sun(canvas, const Offset(8.6, 8.4), 2.7, stroke, rays: 8, rayGap: 1.7);
      } else {
        canvas.save();
        canvas.translate(1, 0);
        canvas.scale(.68);
        _moon(canvas, solid);
        canvas.restore();
      }
      _cloud(canvas, stroke, filled, shift: const Offset(2.4, 2.6));
    } else if (code == 3) {
      _cloud(canvas, stroke, filled);
    } else if (code == 45 || code == 48) {
      _cloud(canvas, stroke, filled, shift: const Offset(0, -1.4));
      for (final y in [19.4, 21.8]) {
        canvas.drawLine(Offset(4.5, y), Offset(19.5, y), stroke);
      }
    } else if (code >= 51 && code <= 57) {
      _cloud(canvas, stroke, filled, shift: const Offset(0, -2.0));
      for (final x in [8.2, 12.0, 15.8]) {
        canvas.drawCircle(Offset(x, 21.2), .75, solid);
      }
    } else if (code >= 71 && code <= 77 || code == 85 || code == 86) {
      _cloud(canvas, stroke, filled, shift: const Offset(0, -2.0));
      for (final x in [8.0, 12.0, 16.0]) {
        _flake(canvas, Offset(x, 21.0), 1.5, stroke);
      }
    } else if (code >= 95) {
      _cloud(canvas, stroke, filled, shift: const Offset(0, -2.2));
      final bolt = Path()
        ..moveTo(13.0, 17.6)
        ..lineTo(9.9, 21.4)
        ..lineTo(12.0, 21.4)
        ..lineTo(10.9, 23.6)
        ..lineTo(14.7, 19.8)
        ..lineTo(12.5, 19.8)
        ..close();
      canvas.drawPath(bolt, solid);
    } else if (code >= 61) {
      _cloud(canvas, stroke, filled, shift: const Offset(0, -2.0));
      for (final x in [8.2, 12.0, 15.8]) {
        canvas.drawLine(Offset(x, 19.2), Offset(x - .9, 22.4), stroke);
      }
    } else {
      _cloud(canvas, stroke, filled);
    }
    canvas.restore();
  }

  void _sun(Canvas canvas, Offset center, double r, Paint paint,
      {int rays = 8, double rayGap = 2.1}) {
    canvas.drawCircle(center, r, paint);
    for (var i = 0; i < rays; i++) {
      final a = i * math.pi * 2 / rays;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + dir * (r + rayGap),
        center + dir * (r + rayGap + 2.1),
        paint,
      );
    }
  }

  void _moon(Canvas canvas, Paint paint) {
    final outer = Path()
      ..addOval(Rect.fromCircle(center: const Offset(11.4, 12), radius: 5.4));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: const Offset(14.4, 10.2), radius: 4.6));
    canvas.drawPath(
      Path.combine(PathOperation.difference, outer, cut),
      paint,
    );
  }

  Path _cloudPath(Offset shift) {
    final p = Path();
    final dx = shift.dx;
    final dy = shift.dy;
    p.moveTo(6.8 + dx, 17.8 + dy);
    p.cubicTo(4.3 + dx, 17.8 + dy, 2.6 + dx, 16.1 + dy, 2.6 + dx, 14.0 + dy);
    p.cubicTo(2.6 + dx, 12.0 + dy, 4.2 + dx, 10.3 + dy, 6.2 + dx, 10.1 + dy);
    p.cubicTo(6.9 + dx, 7.7 + dy, 9.0 + dx, 6.0 + dy, 11.5 + dx, 6.0 + dy);
    p.cubicTo(14.0 + dx, 6.0 + dy, 16.1 + dx, 7.7 + dy, 16.8 + dx, 10.1 + dy);
    p.cubicTo(18.9 + dx, 10.3 + dy, 20.5 + dx, 12.0 + dy, 20.5 + dx, 14.0 + dy);
    p.cubicTo(20.5 + dx, 16.1 + dy, 18.8 + dx, 17.8 + dy, 16.3 + dx, 17.8 + dy);
    p.close();
    return p;
  }

  void _cloud(Canvas canvas, Paint stroke, Paint fill,
      {Offset shift = Offset.zero}) {
    final path = _cloudPath(shift);
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  void _flake(Canvas canvas, Offset c, double r, Paint paint) {
    for (var i = 0; i < 3; i++) {
      final a = i * math.pi / 3;
      final d = Offset(math.cos(a), math.sin(a)) * r;
      canvas.drawLine(c - d, c + d, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherGlyphPainter old) =>
      old.code != code || old.isDay != isDay || old.color != color;
}

/// 图标颜色：晴天暖色、雨雪蓝色、雷暴危险色，其余用次级文字色。
const _moonBlue = Color(0xFF526BB4);
const _moonLight = Color(0xFFBFD6FF);
const _clearSky = Color(0xFFBCE2FF);
const _nightSky = Color(0xFF122345);
const _rainNight = Color(0xFF24364D);

Color weatherTint(BuildContext context, int code, {bool isDay = true}) {
  if (!isDay) return context.isDark ? _moonLight : _moonBlue;
  if (code == 0 || code == 1) return AppTheme.warning;
  if (code >= 95) return AppTheme.danger;
  if (code >= 51) return AppTheme.info;
  return context.textSecondary;
}

/// 天气卡片的柔和底色：在语义表面色上叠一层天气色。
///
/// 不新造整套调色板 —— 深浅色模式都跟着主题走，只是让「晴/雨/雪/雷」
/// 在卡片上有一点可感知的差别，不再是纯白一片。
LinearGradient weatherGradient(
  BuildContext context,
  int code, {
  bool isDay = true,
}) {
  final tint = weatherTint(context, code, isDay: isDay);
  final surface = context.surfaceColor;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final top = Color.alphaBlend(
    tint.withValues(alpha: dark ? .30 : .20),
    surface,
  );
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [top, surface],
  );
}

LinearGradient skyColors(int code, bool isDay) {
  final rainy = code >= 51;
  final clear = code < 3;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: isDay
        ? [clear ? _clearSky : const Color(0xFFB7CCDC), const Color(0xFFEEF5FB)]
        : [
            rainy ? _rainNight : _nightSky,
            clear ? const Color(0xFF344E82) : const Color(0xFF3A5269)
          ],
  );
}
