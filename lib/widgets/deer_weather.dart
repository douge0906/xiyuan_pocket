part of 'deer_art.dart';

/// 和天气页短描述共用 WMO 代码。未知天气保留小鹿，不猜晴雨。
enum DeerSky {
  sun,
  partlyCloudy,
  cloudy,
  fog,
  rain,
  snow,
  storm,
  unknown;

  static DeerSky fromCode(int code) => switch (code) {
        0 => sun,
        1 || 2 => partlyCloudy,
        3 => cloudy,
        45 || 48 => fog,
        >= 51 && <= 57 || >= 61 && <= 67 || >= 80 && <= 82 => rain,
        >= 71 && <= 77 || 85 || 86 => snow,
        95 || 96 || 99 => storm,
        _ => unknown,
      };
}

class DeerWeatherScene extends StatelessWidget {
  const DeerWeatherScene(
      {super.key,
      required this.code,
      required this.isDay,
      required this.temperature});
  final int code;
  final bool isDay;
  final double temperature;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: AspectRatio(
            aspectRatio: 208 / 176,
            child: CustomPaint(
                painter: _WeatherScenePainter(
                    DeerSky.fromCode(code), isDay, temperature >= 23)),
          ),
        ),
      );
}

class _WeatherScenePainter extends CustomPainter {
  const _WeatherScenePainter(this.sky, this.day, this.warm);
  final DeerSky sky;
  final bool day;
  final bool warm;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 208, size.height / 176);
    _DeerDrawing(canvas, !day, _DeerDrawing.lilac)._outdoors(sky, warm);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WeatherScenePainter old) =>
      old.sky != sky || old.day != day || old.warm != warm;
}

extension _Outdoors on _DeerDrawing {
  static const cream = _DeerDrawing.paper;
  static const amber = _DeerDrawing.gold;
  static const coral = Color(0xFFFF715E);
  static const teal = Color(0xFF299E9C);
  static const mist = Color(0xFFC9D9F3);

  void _outdoors(DeerSky sky, bool warm) {
    final chilledDrink = warm && sky != DeerSky.snow;
    final wet = sky == DeerSky.rain || sky == DeerSky.storm;
    final snow = sky == DeerSky.snow;
    final bright = sky == DeerSky.sun || sky == DeerSky.partlyCloudy;
    final light = dark ? mist : cream;
    if (bright) {
      c.save();
      c.translate(12, -3);
      // 月亮由两道弧线围成，不用不透明的背景色遮太阳。
      oval(156, 37, 66, 66, light.withValues(alpha: .22));
      if (dark) {
        fill(
            Path()
              ..moveTo(161, 13)
              ..cubicTo(121, 8, 122, 70, 162, 58)
              ..quadraticBezierTo(176, 54, 179, 42)
              ..cubicTo(161, 49, 147, 28, 161, 13),
            cream);
        sparkle(171, 27, 9, amber);
      } else {
        oval(156, 37, 46, 46, amber);
      }
      if (sky == DeerSky.partlyCloudy) _cloud(160, 59, 1.15, light);
      c.restore();
      _cloud(38, 68, .82, light.withValues(alpha: dark ? .40 : .84));
      sparkle(30, 32, 8, dark ? amber : cream);
      sparkle(184, 92, 7, cream);
      sparkle(46, 19, 4, cream);
    } else if (sky == DeerSky.cloudy || sky == DeerSky.fog) {
      _cloud(143, 34, 1.38, light.withValues(alpha: .75));
      _cloud(49, 50, 1.15, light);
      _cloud(171, 69, .76, light);
    }
    // 远处教学楼的窗灯与近景树木。
    final shadow = dark ? _DeerDrawing.ink : _DeerDrawing.hand;
    final wall = dark ? const Color(0xFF5266A4) : const Color(0xFFAFB6EC);
    for (final x in [31.0, 145.0]) {
      rect(x, 111, 41, 34, 4, wall);
      for (final dx in [6.0, 17.0, 28.0]) {
        for (final y in [118.0, 129.0]) {
          rect(x + dx, y, 6, 6, 1, dark ? amber : cream);
        }
      }
    }
    oval(104, 147, 204, 32, snow ? cream : wall);
    oval(
        99,
        154,
        179,
        32,
        snow
            ? mist
            : dark
                ? wall
                : const Color(0xFFD6D4FF));
    oval(106, 157, 113, 13, shadow.withValues(alpha: .27));
    for (final (x, h) in [(20.0, 51.0), (186.0, 38.0)]) {
      rect(x - 2, 133, 4, 16, 2, _DeerDrawing.ink);
      rect(x - 12, 140 - h, 24, h, 12, dark ? teal : _DeerDrawing.mint);
      if (snow) rect(x - 12, 137 - h, 24, 13, 7, cream);
      line(x - 3, 155 - h, x - 3, 130, cream.withValues(alpha: .4), 3);
    }
    if (wet) {
      _umbrella();
      for (final (x, y) in [
        (23.0, 51.0),
        (42.0, 69.0),
        (15.0, 76.0),
        (56.0, 89.0),
        (180.0, 59.0),
        (192.0, 78.0),
        (174.0, 88.0),
        (49.0, 146.0),
        (174.0, 145.0)
      ]) {
        line(x, y, x - 4, y + 9, dark ? mist : const Color(0xFF498CCA), 3.4);
      }
      if (sky == DeerSky.storm) {
        fill(
            Path()
              ..moveTo(29, 10)
              ..lineTo(10, 35)
              ..lineTo(22, 35)
              ..lineTo(15, 52)
              ..lineTo(41, 24)
              ..lineTo(27, 24)
              ..close(),
            amber);
      }
    }
    c.save();
    c.translate(104, 157);
    final scale = wet ? .74 : .91;
    c.scale(scale, scale);
    c.translate(-80, -138);
    _face(happy: bright && !dark);
    if (!chilledDrink) {
      // 围巾的尾端向左飘，杯子与伞柄放在手掌后面。
      fill(
          Path()
            ..moveTo(53, 106)
            ..quadraticBezierTo(24, 135, 8, 116)
            ..lineTo(10, 132)
            ..lineTo(2, 141)
            ..quadraticBezierTo(30, 150, 57, 129)
            ..close(),
          coral);
      rect(27, 103, 106, 26, 13, coral);
      rect(31, 103, 97, 17, 8, amber);
      for (final x in [43.0, 54.0, 105.0, 116.0]) {
        line(x, 105, x - 3, 118, cream, 4);
      }
    }
    if (wet) {
      line(129, -13, 136, 116, _DeerDrawing.ink, 5);
      stroke(
          Path()
            ..moveTo(136, 115)
            ..lineTo(136, 126)
            ..cubicTo(136, 141, 114, 141, 114, 126),
          _DeerDrawing.orange,
          7);
      line(119, 120, 134, 115, _DeerDrawing.hand, 16);
      oval(47, 124, 24, 17, _DeerDrawing.hand);
    } else {
      if (chilledDrink) {
        line(89, 115, 95, 95, cream, 4);
        line(95, 95, 102, 93, cream, 4);
        rect(61, 105, 38, 37, 8, amber);
        rect(58, 103, 44, 6, 3, cream);
        oval(65, 106, 21, 21, cream);
        oval(65, 106, 16, 16, amber);
        line(65, 100, 65, 112, cream, 1.5);
        line(59, 106, 71, 106, cream, 1.5);
        rect(80, 115, 10, 10, 2, cream);
        rect(69, 125, 9, 9, 2, cream);
      } else {
        oval(102, 123, 26, 22, cream);
        oval(103, 123, 16, 13, coral);
        rect(59, 107, 41, 34, 10, cream);
        rect(61, 107, 37, 5, 3, _DeerDrawing.ink);
        sparkle(80, 126, 10, teal);
      }
      for (final x in [55.0, 105.0]) {
        oval(x, 126, 21, 16, _DeerDrawing.hand);
        oval(x, 123, 6, 3, _DeerDrawing.lilac);
      }
    }
    c.restore();
    if (snow) {
      for (final (x, y) in [
        (21.0, 29.0),
        (46.0, 67.0),
        (151.0, 16.0),
        (185.0, 61.0),
        (23.0, 116.0),
        (60.0, 149.0),
        (155.0, 142.0),
        (167.0, 94.0)
      ]) {
        sparkle(x, y, 9, cream);
        oval(x + 10, y + 13, 5, 5, cream);
      }
    } else if (sky == DeerSky.fog) {
      for (final (x, y) in [
        (4.0, 82.0),
        (21.0, 94.0),
        (148.0, 114.0),
        (132.0, 126.0)
      ]) {
        line(x, y, x + 52, y, light.withValues(alpha: .76), 5);
      }
    }
  }

  void _cloud(double x, double y, double k, Color color) {
    c.save();
    c.translate(x, y);
    c.scale(k, k);
    fill(
        Path()
          ..moveTo(-29, 0)
          ..cubicTo(-37, 0, -36, -17, -23, -15)
          ..cubicTo(-20, -35, 7, -35, 11, -17)
          ..cubicTo(19, -23, 26, -17, 26, -11)
          ..cubicTo(36, -11, 36, 0, 29, 0)
          ..close(),
        color);
    c.restore();
  }

  void _umbrella() {
    line(134, 6, 141, 56, _DeerDrawing.ink, 4);
    // 伞面向右上方倾斜，露出小鹿的双角。
    c.save();
    c.translate(132, 12);
    c.rotate(-.22);
    fill(
        Path()
          ..moveTo(-66, 49)
          ..cubicTo(-54, -15, 54, -15, 66, 49)
          ..quadraticBezierTo(50, 33, 32, 46)
          ..quadraticBezierTo(0, 32, -32, 46)
          ..quadraticBezierTo(-51, 33, -66, 49),
        coral);
    fill(
        Path()
          ..moveTo(-32, 46)
          ..quadraticBezierTo(-25, 1, 0, 1)
          ..quadraticBezierTo(25, 1, 32, 46)
          ..quadraticBezierTo(0, 32, -32, 46),
        amber);
    c.restore();
  }
}
