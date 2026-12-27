import 'package:flutter/material.dart';

part 'deer_campus.dart';
part 'deer_weather.dart';

/// 同一个锡小鹿轮廓，不同动作和道具。小尺寸也直接绘制，不依赖网络图片。
enum EmptyArtVariant {
  box,
  inbox,
  subscribe,
  search,
  offline,
  calendar,
  report,
  book,
  wallet,
  classroom,
  todo,
  done,
  parcel,
  printer,
  note,
  upload,
  download,
  identity,
  game,
  lock,
}

class DeerArt extends StatelessWidget {
  const DeerArt(this.variant,
      {super.key, this.size = 96, this.color, this.scenery = true});

  final EmptyArtVariant variant;
  final double size;
  final Color? color;
  final bool scenery;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: _DeerArtPainter(
                    variant,
                    Theme.of(context).brightness == Brightness.dark,
                    color ?? Theme.of(context).colorScheme.primary,
                    scenery),
              )),
        ),
      );
}

class _DeerArtPainter extends CustomPainter {
  const _DeerArtPainter(this.scene, this.dark, this.tint, this.scenery);
  final EmptyArtVariant scene;
  final bool dark;
  final Color tint;
  final bool scenery;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final side = size.shortestSide;
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 160, side / 160);
    _DeerDrawing(canvas, dark, tint).draw(scene, scenery);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DeerArtPainter old) =>
      old.scene != scene ||
      old.dark != dark ||
      old.tint != tint ||
      old.scenery != scenery;
}

/// 使用 160 × 160 设计坐标。道具前后分层，双手盖住物件的边缘。
class _DeerDrawing {
  const _DeerDrawing(this.c, this.dark, this.tint);
  final Canvas c;
  final bool dark;
  final Color tint;
  static const purple = Color(0xFF6127E7);
  static const hand = Color(0xFF946AFF);
  static const ink = Color(0xFF42208F);
  static const lilac = Color(0xFFC8B6FF);
  static const paper = Color(0xFFFFFCF5);
  static const orange = Color(0xFFF79A40);
  static const gold = Color(0xFFFFCF64);
  static const mint = Color(0xFF4DCCAB);
  static const pink = Color(0xFFFF90AB);

  void oval(double x, double y, double w, double h, Color color) => c.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: w, height: h),
      Paint()..color = color);

  void rect(double x, double y, double w, double h, double r, Color color) =>
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
          Paint()..color = color);

  void fill(Path p, Color color) => c.drawPath(p, Paint()..color = color);
  void stroke(Path p, Color color, double width) => c.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round);

  void line(double x, double y, double x2, double y2, Color color,
          double width) =>
      stroke(
          Path()
            ..moveTo(x, y)
            ..lineTo(x2, y2),
          color,
          width);

  void sparkle(double x, double y, double radius, Color color) {
    final r = radius;
    fill(
        Path()
          ..moveTo(x, y - r)
          ..quadraticBezierTo(x + r * .13, y - r * .14, x + r * .84, y)
          ..quadraticBezierTo(x + r * .13, y + r * .14, x, y + r)
          ..quadraticBezierTo(x - r * .13, y + r * .14, x - r * .84, y)
          ..quadraticBezierTo(x - r * .13, y - r * .14, x, y - r),
        color);
  }

  void draw(EmptyArtVariant v, bool scenery) {
    if (scenery) {
      final halo = Color.lerp(const Color(0xFFAB8DFF), tint, .18)!;
      oval(80, 86, 130, 120, halo.withValues(alpha: dark ? 0.19 : .14));
      oval(81, 147, 117, 12, halo.withValues(alpha: dark ? 0.27 : .22));
      sparkle(19, 47, 10, gold);
      sparkle(145, 83, 9, dark ? lilac : hand);
      oval(137, 33, 7, 7, mint);
      oval(17, 104, 6, 6, pink);
    }
    final happy = v == EmptyArtVariant.done ||
        v == EmptyArtVariant.todo ||
        v == EmptyArtVariant.game;
    final quiet = v == EmptyArtVariant.offline;
    final curious = v == EmptyArtVariant.search;
    _face(happy: happy, quiet: quiet, curious: curious);
    if (quiet) {
      oval(122, 34, 43, 19, paper);
      oval(119, 27, 22, 21, paper);
      line(108, 19, 134, 45, ink, 5);
      line(126, 51, 122, 58, const Color(0xFF59BDFF), 4);
    }
    if (happy) {
      sparkle(128, 40, 9, gold);
      line(27, 23, 22, 16, pink, 4);
      line(137, 18, 143, 13, mint, 4);
    }
    switch (v) {
      case EmptyArtVariant.box:
        _openBox();
      case EmptyArtVariant.parcel:
        _parcel();
      case EmptyArtVariant.inbox:
      case EmptyArtVariant.subscribe:
        _mail(v == EmptyArtVariant.subscribe);
      case EmptyArtVariant.search:
        _lens();
        return;
      case EmptyArtVariant.offline:
        _plug();
        return;
      case EmptyArtVariant.book:
        _book();
      case EmptyArtVariant.wallet:
        _wallet();
      case EmptyArtVariant.classroom:
        _school();
      case EmptyArtVariant.printer:
        _printer();
      case EmptyArtVariant.game:
        _game();
      case EmptyArtVariant.lock:
        _lock();
      case EmptyArtVariant.done:
        _done();
      case EmptyArtVariant.identity:
        _badge();
      case EmptyArtVariant.calendar:
      case EmptyArtVariant.report:
      case EmptyArtVariant.todo:
      case EmptyArtVariant.note:
      case EmptyArtVariant.upload:
      case EmptyArtVariant.download:
        _document(v);
    }
    for (final side in [-1, 1]) {
      final x = side.toDouble();
      final reach =
          v == EmptyArtVariant.done || v == EmptyArtVariant.lock ? 25 : 32;
      line(80 + x * (reach + 11), 118, 80 + x * reach, 126, ink, 17);
      line(80 + x * (reach + 11), 116, 80 + x * reach, 124, hand, 15);
      oval(80 + x * reach, 121, 6, 4, const Color(0xFFB89CFF));
    }
  }

  void _face({bool happy = false, bool quiet = false, bool curious = false}) {
    // 鹿角与探出画面的耳朵沿用应用图标的造型。
    c.save();
    c.translate(80, 85);
    c.rotate(quiet
        ? 0.14
        : curious
            ? -.18
            : happy
                ? 0.065
                : -.08);
    c.translate(-80, -85);
    final violet = dark ? const Color(0xFF8450FF) : purple;
    final head = Path()
      ..moveTo(31, 119)
      ..cubicTo(23, 95, 31, 45, 80, 45)
      ..cubicTo(125, 45, 136, 87, 129, 119)
      ..cubicTo(124, 151, 36, 151, 31, 119);
    final horns = Path()
      ..moveTo(62, 53)
      ..lineTo(52, 28)
      ..lineTo(39, 19)
      ..moveTo(52, 28)
      ..lineTo(59, 14)
      ..moveTo(98, 53)
      ..lineTo(109, 28)
      ..lineTo(122, 19)
      ..moveTo(109, 28)
      ..lineTo(102, 14);
    stroke(horns, violet, 12);
    for (final side in [-1, 1]) {
      c.save();
      c.translate(80, 0);
      c.scale(side.toDouble(), 1);
      fill(
          Path()
            ..moveTo(26, 65)
            ..quadraticBezierTo(41, 46, 63, 50)
            ..quadraticBezierTo(61, 72, 37, 76)
            ..close(),
          violet);
      fill(
          Path()
            ..moveTo(39, 64)
            ..quadraticBezierTo(47, 55, 56, 56)
            ..quadraticBezierTo(52, 65, 43, 68)
            ..close(),
          hand);
      c.restore();
    }
    c.drawPath(
        head,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                dark ? const Color(0xFF986CFF) : const Color(0xFF7845FC),
                violet,
                const Color(0xFF4921BE)
              ]).createShader(const Rect.fromLTWH(30, 45, 100, 100)));
    for (final x in [59.0, 101.0]) {
      if (happy) {
        stroke(
            Path()
              ..moveTo(x - 5, 86)
              ..quadraticBezierTo(x, 76, x + 5, 86),
            paper,
            4);
      } else if (quiet) {
        line(x - 4, 85, x + 4, 85, paper, 4.5);
      } else {
        line(x, 77, x, 86, paper, 7.5);
      }
      oval(x + (x < 80 ? -7 : 7), 94, 13, 5.5, const Color(0xFFB587FF));
    }
    if (happy) {
      stroke(
          Path()
            ..moveTo(76, 90)
            ..quadraticBezierTo(80, 95, 84, 90),
          paper,
          2.8);
    }
    c.restore();
  }

  void _parcel() {
    rect(41, 101, 78, 48, 7, const Color(0xffD87330));
    rect(41, 101, 78, 43, 6, orange);
    rect(38, 99, 84, 14, 4, gold);
    rect(73, 99, 14, 23, 1, paper);
    rect(83, 126, 23, 11, 2, paper);
    for (final x in [87.0, 91.0, 94.0, 98.0, 102.0]) {
      line(x, 129, x, 134, ink, x == 98 ? 2.2 : 1.4);
    }
    line(60, 133, 60, 124, paper, 2.6);
    stroke(
        Path()
          ..moveTo(56, 128)
          ..lineTo(60, 124)
          ..lineTo(64, 128),
        paper,
        2.6);
  }

  void _openBox() {
    fill(
        Path()
          ..moveTo(41, 109)
          ..lineTo(80, 97)
          ..lineTo(119, 109)
          ..lineTo(80, 124)
          ..close(),
        const Color(0xFF995221));
    fill(
        Path()
          ..moveTo(41, 109)
          ..lineTo(80, 120)
          ..lineTo(119, 109)
          ..lineTo(117, 141)
          ..lineTo(80, 151)
          ..lineTo(43, 141)
          ..close(),
        orange);
    fill(
        Path()
          ..moveTo(80, 120)
          ..lineTo(119, 109)
          ..lineTo(117, 141)
          ..lineTo(80, 151),
        const Color(0xFFDD7230));
    fill(
        Path()
          ..moveTo(41, 109)
          ..lineTo(80, 120)
          ..lineTo(119, 109)
          ..lineTo(134, 118)
          ..lineTo(95, 131)
          ..lineTo(80, 120)
          ..lineTo(65, 131)
          ..lineTo(26, 118)
          ..close(),
        gold);
    sparkle(81, 103, 10, paper);
  }

  void _mail(bool add) {
    rect(41, 102, 78, 47, 6, const Color(0xFF64ADEA));
    rect(41, 101, 78, 45, 6, const Color(0xFF9DD7FF));
    fill(
        Path()
          ..moveTo(43, 144)
          ..lineTo(80, 115)
          ..lineTo(117, 144),
        const Color(0xFFBDE9FF));
    fill(
        Path()
          ..moveTo(42, 103)
          ..quadraticBezierTo(42, 100, 48, 100)
          ..lineTo(112, 100)
          ..quadraticBezierTo(118, 100, 118, 103)
          ..lineTo(85, 128)
          ..quadraticBezierTo(80, 132, 75, 128)
          ..close(),
        paper);
    oval(80, 123, 15, 15, pink);
    if (add) {
      oval(110, 102, 29, 29, mint);
      line(103, 102, 117, 102, paper, 4);
      line(110, 95, 110, 109, paper, 4);
    }
  }

  void _lens() {
    line(107, 101, 132, 134, ink, 14);
    line(108, 101, 132, 134, orange, 10);
    oval(102, 82, 56, 56, ink);
    oval(102, 82, 50, 50, gold);
    oval(102, 82, 38, 38, const Color(0xffA3DEFA));
    line(102, 72, 102, 87, purple, 10);
    stroke(
        Path()
          ..moveTo(89, 77)
          ..quadraticBezierTo(90, 70, 97, 68),
        paper,
        3);
    line(131, 119, 117, 127, hand, 16);
    oval(50, 130, 22, 15, hand);
  }

  void _plug() {
    stroke(
        Path()
          ..moveTo(23, 140)
          ..quadraticBezierTo(29, 153, 55, 129)
          ..moveTo(139, 140)
          ..quadraticBezierTo(132, 153, 103, 129),
        ink,
        6);
    rect(47, 113, 23, 26, 6, gold);
    rect(65, 111, 6, 31, 2, orange);
    line(71, 120, 78, 120, gold, 5);
    line(71, 132, 78, 132, gold, 5);
    rect(92, 113, 23, 26, 6, lilac);
    rect(90, 111, 6, 31, 2, hand);
    line(39, 119, 49, 126, hand, 15);
    line(122, 119, 112, 126, hand, 15);
  }

  void _book() {
    rect(36, 107, 88, 42, 5, const Color(0xff18A791));
    for (final d in [-1.0, 1.0]) {
      c.save();
      c.translate(80, 0);
      c.scale(d, 1);
      fill(
          Path()
            ..moveTo(0, 109)
            ..quadraticBezierTo(16, 96, 39, 101)
            ..lineTo(39, 141)
            ..quadraticBezierTo(16, 137, 0, 147),
          paper);
      for (final y in [115.0, 123.0, 131.0]) {
        stroke(
            Path()
              ..moveTo(8, y)
              ..quadraticBezierTo(18, y - 5, 27, y - 4),
            lilac,
            2.6);
      }
      c.restore();
    }
    line(80, 109, 80, 146, orange, 2);
    fill(
        Path()
          ..moveTo(99, 101)
          ..lineTo(107, 100)
          ..lineTo(107, 119)
          ..lineTo(103, 116)
          ..lineTo(99, 119),
        pink);
  }

  void _wallet() {
    rect(41, 106, 77, 43, 9, const Color(0xFF15937C));
    c.save();
    c.translate(54, 103);
    c.rotate(-.12);
    rect(0, 0, 49, 25, 3, gold);
    line(5, 6, 44, 6, orange, 3);
    c.restore();
    rect(40, 113, 77, 34, 6, mint);
    rect(87, 120, 32, 17, 5, paper);
    oval(95, 128, 7, 7, orange);
    oval(127, 54, 23, 23, orange);
    oval(126, 53, 18, 18, gold);
    sparkle(126, 53, 7, paper);
  }

  void _school() {
    rect(38, 111, 84, 37, 3, paper);
    rect(38, 107, 84, 7, 2, mint);
    for (final x in [49.0, 59.0, 101.0, 111.0]) {
      for (final y in [120.0, 132.0]) {
        rect(x - 3, y, 6, 7, 1, hand);
      }
    }
    rect(65, 106, 30, 42, 2, gold);
    fill(
        Path()
          ..moveTo(61, 110)
          ..lineTo(80, 97)
          ..lineTo(99, 110),
        orange);
    oval(80, 117, 14, 14, paper);
    stroke(
        Path()
          ..moveTo(80, 113)
          ..lineTo(80, 117)
          ..lineTo(84, 119),
        ink,
        2);
    rect(74, 130, 12, 18, 2, ink);
    line(36, 148, 124, 148, hand, 4);
  }

  void _printer() {
    rect(55, 99, 50, 16, 3, paper);
    rect(38, 109, 84, 32, 7, const Color(0xff81CCE7));
    oval(105, 117, 6, 6, mint);
    rect(52, 123, 56, 9, 3, ink);
    rect(57, 128, 46, 23, 2, paper);
    line(65, 135, 91, 135, lilac, 3);
    line(65, 143, 84, 143, lilac, 3);
  }

  void _game() {
    rect(38, 105, 84, 39, 18, lilac);
    rect(42, 103, 76, 36, 16, paper);
    line(57, 121, 73, 121, ink, 5);
    line(65, 113, 65, 129, ink, 5);
    oval(93, 125, 9, 9, orange);
    oval(101, 116, 9, 9, pink);
  }

  void _lock() {
    stroke(
        Path()
          ..moveTo(63, 120)
          ..lineTo(63, 111)
          ..cubicTo(63, 91, 97, 91, 97, 111)
          ..lineTo(97, 120),
        paper,
        7);
    rect(51, 114, 58, 35, 6, gold);
    oval(80, 128, 10, 10, ink);
    line(80, 130, 80, 137, ink, 5);
  }

  void _done() {
    oval(80, 124, 57, 57, paper);
    oval(80, 124, 47, 47, mint);
    stroke(
        Path()
          ..moveTo(68, 124)
          ..lineTo(76, 132)
          ..lineTo(92, 116),
        paper,
        7);
  }

  void _badge() {
    rect(41, 103, 78, 44, 6, paper);
    oval(61, 119, 12, 12, hand);
    rect(51, 126, 20, 10, 4, lilac);
    line(80, 116, 100, 116, mint, 5);
    line(80, 128, 94, 128, lilac, 4);
  }

  void _document(EmptyArtVariant v) {
    rect(46, 101, 68, 49, 6, lilac);
    rect(46, 99, 68, 47, 6, paper);
    if (v == EmptyArtVariant.calendar) {
      rect(46, 100, 68, 13, 3, pink);
      for (final x in [60.0, 100.0]) {
        line(x, 97, x, 105, gold, 5);
      }
      for (final x in [65.0, 80.0, 95.0]) {
        for (final y in [122.0, 134.0]) {
          rect(x - 4, y - 3, 8, 6, 2, x == 80 && y == 122 ? pink : lilac);
        }
      }
    } else if (v == EmptyArtVariant.report) {
      for (final i in [0, 1, 2]) {
        rect(59 + i * 16, 127 - i * 8, 10, 10 + i * 8, 2,
            [lilac, mint, orange][i]);
      }
      sparkle(67, 112, 9, gold);
    } else if (v == EmptyArtVariant.upload || v == EmptyArtVariant.download) {
      final up = v == EmptyArtVariant.upload;
      final end = up ? 109.0 : 131.0;
      final start = up ? 119.0 : 121.0;
      line(80, 109, 80, 131, mint, 6);
      stroke(
          Path()
            ..moveTo(70, start)
            ..lineTo(80, end)
            ..lineTo(90, start),
          mint,
          6);
      line(64, 139, 96, 139, hand, 4);
    } else {
      for (final y in [112.0, 123.0, 134.0]) {
        if (v == EmptyArtVariant.todo) {
          stroke(
              Path()
                ..moveTo(57, y)
                ..lineTo(60, y + 3)
                ..lineTo(65, y - 3),
              mint,
              3);
        }
        line(v == EmptyArtVariant.todo ? 72 : 59, y, y == 134 ? 86 : 97, y,
            lilac, 3);
      }
      if (v == EmptyArtVariant.note) {
        line(112, 106, 90, 135, orange, 8);
        line(113, 105, 116, 101, pink, 8);
        line(90, 135, 87, 139, ink, 4);
      }
    }
  }
}
