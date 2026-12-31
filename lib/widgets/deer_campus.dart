part of 'deer_art.dart';

/// 小鹿手上的道具和页面内容一一对应。背景与前景独立于空状态插图。
enum CampusScene {
  home(EmptyArtVariant.book),
  profile(EmptyArtVariant.identity),
  login(EmptyArtVariant.lock),
  services(EmptyArtVariant.search),
  grades(EmptyArtVariant.report),
  card(EmptyArtVariant.wallet),
  classroom(EmptyArtVariant.classroom),
  study(EmptyArtVariant.book),
  calendar(EmptyArtVariant.calendar),
  textbooks(EmptyArtVariant.book),
  tasks(EmptyArtVariant.todo),
  electricity(null);

  const CampusScene(this.prop);
  // 电费场景单独绘制双手托灯的动作。
  final EmptyArtVariant? prop;
}

class CampusDeer extends StatelessWidget {
  const CampusDeer(this.scene, {super.key, required this.width});

  final CampusScene scene;
  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: width,
            height: width * .68,
            child: CustomPaint(
              painter: _CampusPainter(
                  scene, Theme.of(context).brightness == Brightness.dark),
            ),
          ),
        ),
      );
}

class _CampusPainter extends CustomPainter {
  const _CampusPainter(this.scene, this.dark);
  final CampusScene scene;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 136);
    _DeerDrawing(canvas, dark, _DeerDrawing.hand).campus(scene);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CampusPainter old) =>
      old.scene != scene || old.dark != dark;
}

extension _CampusDrawing on _DeerDrawing {
  static const _white = _DeerDrawing.paper;
  static const _violet = _DeerDrawing.hand;
  static const _lilac = _DeerDrawing.lilac;
  static const _mint = _DeerDrawing.mint;
  static const _amber = _DeerDrawing.orange;
  static const _gold = _DeerDrawing.gold;
  static const _rose = _DeerDrawing.pink;
  static const _teal = Color(0xFF179D91);

  void campus(CampusScene scene) {
    final shade = scene == CampusScene.card || scene == CampusScene.classroom
        ? _teal
        : _violet;
    oval(101, 118, 176, 16, shade.withValues(alpha: dark ? .30 : .14));
    oval(100, 117, 111, 9, shade.withValues(alpha: .22));
    switch (scene) {
      case CampusScene.home:
        _schoolBell();
      case CampusScene.login:
      case CampusScene.profile:
        _campusGate();
      case CampusScene.services:
        _serviceTiles();
      case CampusScene.grades:
        _notebooks();
      case CampusScene.card:
        _payCard();
      case CampusScene.tasks:
        _tasks();
      case CampusScene.textbooks:
        _textbooks();
      case CampusScene.calendar:
        _calendar();
      case CampusScene.study:
        _study();
      case CampusScene.classroom:
        _classroom();
      case CampusScene.electricity:
        _electricity();
    }

    final prop = scene.prop;
    if (prop != null) {
      c.save();
      c.translate(36, 0);
      c.scale(.8);
      draw(prop, false);
      c.restore();
    }

    if (scene == CampusScene.study) {
      _graduationCap();
    } else if (scene == CampusScene.grades) {
      // 尖端指向成绩单的铅笔。
      line(141, 111, 175, 74, _amber, 11);
      line(138, 110, 171, 74, _gold, 6);
      line(174, 75, 179, 69, _rose, 11);
      line(140, 112, 134, 119, _DeerDrawing.ink, 4);
    } else if (scene == CampusScene.card) {
      for (var i = 0; i < 3; i++) {
        final y = 117.0 - i * 7;
        rect(24, y - 2, 38, 7, 3, _amber);
        oval(43, y, 38, 8, _gold);
        line(34, y - 1, 42, y - 2, _white, 2);
      }
      oval(151, 106, 34, 34, _amber);
      oval(149, 104, 28, 28, _gold);
      sparkle(149, 104, 9, _white);
    }
    sparkle(57, 41, 7, _gold);
    sparkle(141, 20, 6, dark ? _lilac : _violet);
  }

  void _schoolBell() {
    // 早课的闹钟和摞起来的教材。
    c.save();
    c.translate(37, 77);
    c.rotate(-.22);
    line(-13, 16, -21, 26, _teal, 6);
    line(13, 16, 21, 26, _teal, 6);
    oval(-16, -19, 20, 15, _gold);
    oval(16, -19, 20, 15, _gold);
    oval(0, 0, 49, 49, _mint);
    oval(0, 0, 37, 37, _white);
    line(-7, -9, 0, 0, _teal, 4);
    line(0, 0, 10, -4, _teal, 4);
    c.restore();
    for (var i = 0; i < 3; i++) {
      final x = i == 1 ? 136.0 : 142.0;
      final y = 102.0 - 16 * i;
      rect(x, y, 46, 15, 4, [_mint, _rose, _gold][i]);
      rect(x + 12, y + 4, 34, 7, 2, _white);
    }
    sparkle(163, 40, 11, _gold);
    sparkle(25, 31, 7, _mint);
  }

  void _campusGate() {
    final stone = dark ? const Color(0xFF9788CC) : _lilac;
    oval(34, 47, 29, 29, _gold);
    rect(8, 50, 42, 10, 5, _white);
    oval(20, 49, 14, 14, _white);
    rect(21, 81, 158, 34, 4, stone);
    rect(139, 60, 32, 54, 3, stone);
    line(155, 35, 155, 61, _violet, 3);
    fill(
        Path()
          ..moveTo(156, 34)
          ..lineTo(179, 41)
          ..lineTo(156, 47)
          ..close(),
        _rose);
    rect(135, 58, 40, 6, 2, _violet);
    oval(155, 75, 16, 16, _white);
    line(155, 70, 155, 75, _violet, 2);
    line(155, 75, 159, 77, _violet, 2);
    for (final x in [36.0, 47.0, 58.0, 142.0, 153.0, 164.0]) {
      for (final y in [89.0, 100.0]) {
        rect(x, y, 5, 7, 1, _white);
      }
    }
    for (final x in [23.0, 177.0]) {
      oval(x, 88, 21, 44, _mint);
      line(x, 93, x, 115, _teal, 3);
      oval(x + 5, 109, 26, 13, _teal);
      oval(x - 8, 111, 22, 12, _mint);
    }
  }

  void _serviceTiles() {
    c.save();
    c.translate(31, 62);
    c.rotate(-.18);
    rect(-19, -19, 38, 38, 10, _mint);
    stroke(
        Path()
          ..moveTo(-10, 0)
          ..lineTo(-2, 8)
          ..lineTo(11, -7),
        _white,
        5);
    c.restore();
    c.save();
    c.translate(166, 52);
    c.rotate(.21);
    rect(-19, -19, 38, 38, 10, _rose);
    rect(-14, -10, 28, 23, 4, _white);
    for (final x in [-7.0, 7.0]) {
      line(x, -14, x, -7, _violet, 4);
      line(x, 3, x, 5, _rose, 5);
    }
    c.restore();
    for (final dx in [0.0, 14.0]) {
      for (final dy in [0.0, 14.0]) {
        rect(27 + dx, 92 + dy, 11, 11, 3, dx == dy ? _violet : _lilac);
      }
    }
    sparkle(172, 101, 13, _gold);
    oval(42, 24, 8, 8, _rose);
  }

  void _notebooks() {
    for (var i = 0; i < 3; i++) {
      final x = 13.0 + (i % 2) * 7;
      final y = 103.0 - i * 13;
      rect(x, y, 64, 14, 6, [_violet, _mint, _amber][i]);
      rect(x + 5, y + 3, 57, 8, 3, _white);
    }
    sparkle(28, 53, 13, _gold);
    oval(17, 29, 6, 6, _rose);
    for (var i = 0; i < 3; i++) {
      rect(141 + 14.0 * i, 68 - 12.0 * i, 10, 42 + 12.0 * i, 4,
          _lilac.withValues(alpha: .65));
    }
    stroke(
        Path()
          ..moveTo(145, 54)
          ..lineTo(160, 39)
          ..lineTo(166, 42)
          ..lineTo(181, 26)
          ..moveTo(168, 26)
          ..lineTo(181, 26)
          ..lineTo(181, 39),
        _teal,
        4);
  }

  void _textbooks() {
    // 暖色台灯照向翻开的课本。左侧书脊与书签不盖住鹿角。
    c.save();
    c.translate(18, 114);
    c.rotate(-.055);
    rect(-4, -51, 15, 53, 3, _teal);
    rect(-1, -43, 9, 3, 1, _mint);
    rect(-1, -7, 9, 3, 1, _mint);
    rect(12, -63, 16, 65, 3, _rose);
    rect(16, -56, 8, 20, 2, _white);
    line(17, -10, 23, -10, _white, 2.5);
    c.restore();
    c.save();
    c.translate(48, 114);
    c.rotate(.22);
    rect(-5, -51, 15, 52, 3, _gold);
    rect(-2, -43, 9, 3, 1, _amber);
    rect(-2, -36, 9, 3, 1, _amber);
    c.restore();
    oval(161, 112, 54, 11, _amber);
    line(165, 110, 180, 78, _teal, 6);
    line(180, 78, 160, 51, _teal, 6);
    oval(180, 78, 11, 11, _mint);
    oval(180, 78, 5, 5, _white);
    c.save();
    c.translate(153, 56);
    c.rotate(.45);
    oval(0, 14, 40, 38, _gold.withValues(alpha: dark ? .20 : .28));
    oval(0, 10, 17, 17, _gold);
    rect(-5, -18, 10, 9, 4, _amber);
    fill(
        Path()
          ..moveTo(-21, 8)
          ..lineTo(-11, -9)
          ..quadraticBezierTo(0, -18, 11, -9)
          ..lineTo(21, 8)
          ..close(),
        _amber);
    line(-20, 8, 20, 8, _gold, 5);
    line(7, -4, 12, 3, _white, 3);
    c.restore();
    sparkle(28, 34, 10, _gold);
    sparkle(182, 42, 7, _rose);
    sparkle(150, 89, 6, _gold);
  }

  void _tasks() {
    // 左边是便签，右边的沙漏提醒还有时间。正中的小鹿拿着勾选清单。
    c.save();
    c.translate(34, 72);
    c.rotate(-.19);
    rect(-23, -23, 48, 56, 7, _amber);
    rect(-23, -27, 48, 56, 7, _gold);
    rect(-11, -32, 25, 11, 2, _rose);
    for (final y in [-10.0, 2.0, 14.0]) {
      line(-13, y, -10, y + 3, _teal, 3);
      line(-10, y + 3, -5, y - 3, _teal, 3);
      line(2, y, 15, y, _white, 3.5);
    }
    c.restore();
    c.save();
    c.translate(165, 82);
    c.rotate(.15);
    rect(-17, -25, 34, 50, 14, _white);
    oval(0, -13, 26, 15, _gold);
    line(0, -12, 0, 11, _amber, 3);
    oval(0, 16, 26, 11, _amber);
    for (final y in [-27.0, 19.0]) {
      rect(-23, y, 46, 10, 5, _teal);
      rect(-23, y, 46, 6, 3, _mint);
    }
    c.restore();
    sparkle(174, 32, 10, _gold);
    sparkle(38, 114, 8, _violet);
    oval(15, 33, 6, 6, _mint);
  }

  void _calendar() {
    // 小鹿手持翻页日历。两侧的朝阳和树叶区分学期更替。
    oval(36, 55, 35, 35, _gold);
    for (final (x, y, dx, dy) in const [
      (11.0, 47.0, 5.0, 2.0),
      (19.0, 34.0, 4.0, 5.0),
      (34.0, 27.0, 0.0, 5.0),
      (50.0, 31.0, -2.0, 5.0),
    ]) {
      line(x, y, x + dx, y + dy, _amber, 3.5);
    }
    rect(8, 65, 55, 10, 5, _white);
    rect(17, 58, 31, 12, 6, _white);
    for (final (x, y, r) in const [(26.0, 95.0, -.5), (42.0, 104.0, .5)]) {
      c.save();
      c.translate(x, y);
      c.rotate(r);
      oval(0, 0, 17, 35, _mint);
      line(0, -4, 0, 16, _teal, 2.5);
      c.restore();
    }
    c.save();
    c.translate(161, 76);
    c.rotate(.19);
    rect(-22, -25, 46, 60, 6, _teal);
    rect(-18, -29, 45, 58, 6, _mint);
    line(-5, -16, 16, -16, _white, 4);
    for (final i in [0, 1, 2]) {
      final y = -5.0 + i * 10;
      oval(-8, y, 5, 5, i == 1 ? _gold : _teal);
      line(-1, y, 13, y, _white, 3.5);
    }
    c.restore();
    line(155, 110, 173, 101, _amber, 5);
    line(173, 101, 185, 85, _amber, 5);
    oval(176, 98, 17, 10, _gold);
    sparkle(166, 31, 11, _rose);
    oval(182, 44, 6, 6, _violet);
  }

  void _study() {
    // 左边的三本书用不同书签区分，右侧是系着缎带的卷轴。
    for (final i in [0, 1, 2]) {
      final x = 15.0 + i * 5, y = 104.0 - i * 15;
      rect(x, y, 58, 15, 5, [_violet, _teal, _amber][i]);
      rect(x + 4, y + 3, 52, 9, 3, _white);
      rect(x + 12, y + 6, 9, 11, 2, i == 1 ? _gold : _rose);
    }
    c.save();
    c.translate(162, 85);
    c.rotate(.4);
    rect(-16, -37, 32, 74, 6, _gold);
    rect(-12, -36, 24, 70, 5, _white);
    oval(0, -35, 32, 10, _amber);
    oval(0, -35, 20, 5, _white);
    rect(-17, -4, 34, 12, 3, _rose);
    for (final side in [-1, 1]) {
      line(0, 4, side * 9, 19, _rose, 6);
    }
    oval(0, 3, 18, 18, _amber);
    oval(0, 2, 13, 13, _gold);
    sparkle(0, 2, 5, _white);
    c.restore();
    sparkle(28, 42, 11, _gold);
    oval(183, 28, 6, 6, _mint);
  }

  void _graduationCap() {
    c.save();
    c.translate(99, 26);
    c.rotate(-.13);
    const navy = Color(0xFF30316D);
    rect(-17, 1, 34, 16, 6, navy);
    fill(
        Path()
          ..moveTo(-32, 1)
          ..lineTo(0, -10)
          ..lineTo(32, 1)
          ..lineTo(0, 11)
          ..close(),
        const Color(0xFF494AA0));
    stroke(
        Path()
          ..moveTo(0, 0)
          ..lineTo(23, 6)
          ..lineTo(23, 19),
        _gold,
        2.8);
    oval(0, 0, 7, 5, _gold);
    line(23, 17, 23, 23, _amber, 6);
    c.restore();
  }

  void _classroom() {
    // 课室一角。左边是带粉笔槽的黑板，右边是挂钟，鹿捧着教学楼模型。
    c.save();
    c.translate(47, 74);
    c.rotate(-.09);
    rect(-37, -30, 77, 61, 7, _amber);
    rect(-33, -26, 70, 53, 4, _teal);
    line(-25, -15, -3, -15, _white, 3);
    line(-25, -7, -13, -7, _mint, 3);
    stroke(
        Path()
          ..moveTo(-23, 7)
          ..lineTo(-17, 13)
          ..lineTo(-6, 1),
        _white,
        3);
    rect(-39, 26, 81, 7, 3.5, _gold);
    rect(-26, 21, 13, 5, 2, _white);
    c.restore();

    oval(164, 62, 48, 48, _violet);
    oval(164, 60, 46, 46, _lilac);
    oval(164, 60, 37, 37, _white);
    line(164, 48, 164, 60, _violet, 3.5);
    line(164, 60, 173, 65, _violet, 3.5);
    oval(164, 60, 6, 6, _amber);
    for (final y in [109.0, 96.0]) {
      rect(132, y - 2, 49, 13, 5, y == 109 ? _teal : _amber);
      rect(137, y + 1, 44, 7, 3, _white);
      line(156, y + 4, 174, y + 4, _lilac, 1.6);
    }
    sparkle(32, 25, 8, _mint);
    oval(186, 85, 6, 6, _rose);
  }

  void _electricity() {
    // 一根电线从左边的插头绕到灯座，灯光在夜间更明显。
    stroke(
        Path()
          ..moveTo(38, 82)
          ..cubicTo(29, 120, 48, 115, 64, 109)
          ..quadraticBezierTo(79, 104, 98, 120),
        _teal,
        5);
    c.save();
    c.translate(38, 78);
    c.rotate(-.31);
    line(-6, -16, -6, -29, _teal, 5);
    line(6, -16, 6, -29, _teal, 5);
    rect(-14, -20, 28, 24, 9, _mint);
    rect(-17, -21, 34, 6, 3, _teal);
    line(-5, -10, 5, -10, _white, 3);
    c.restore();

    // 带闪电标记的电池。
    c.save();
    c.translate(164, 91);
    c.rotate(.22);
    rect(-9, -34, 18, 14, 4, _teal);
    rect(-19, -28, 38, 55, 8, _teal);
    rect(-15, -24, 30, 47, 5, _white);
    rect(-13, -10, 26, 31, 4, _mint);
    fill(
        Path()
          ..moveTo(3, -17)
          ..lineTo(-9, 2)
          ..lineTo(-1, 2)
          ..lineTo(-5, 16)
          ..lineTo(10, -4)
          ..lineTo(2, -4)
          ..close(),
        _teal);
    c.restore();
    sparkle(171, 34, 10, _gold);
    oval(26, 26, 7, 7, _rose);

    c.save();
    c.translate(36, 0);
    c.scale(.8);
    _face(happy: true);
    c.restore();

    oval(100, 99, 72, 64, _gold.withValues(alpha: dark ? .23 : .12));
    rect(91, 108, 18, 15, 6, _DeerDrawing.ink);
    rect(89, 111, 22, 4, 2, _lilac);
    rect(91, 117, 18, 3, 2, _lilac);
    rect(90, 98, 20, 13, 4, _amber);
    oval(100, 94, 35, 34, _amber);
    oval(100, 92, 33, 31, _gold);
    stroke(
        Path()
          ..moveTo(97, 105)
          ..lineTo(94, 93)
          ..lineTo(100, 97)
          ..lineTo(106, 93)
          ..lineTo(103, 105),
        _white,
        2.5);
    oval(94, 85, 8, 5, _white);
    for (final d in [-1.0, 1.0]) {
      line(100 + 22 * d, 88, 100 + 28 * d, 85, _gold, 3);
      line(100 + 24 * d, 96, 100 + 31 * d, 97, _gold, 3);
      line(100 + 28 * d, 109, 100 + 16 * d, 105, _violet, 13);
    }
  }

  void _payCard() {
    c.save();
    c.translate(12, 64);
    c.rotate(-.21);
    rect(0, 0, 78, 48, 8, _teal);
    rect(9, 10, 17, 12, 3, _gold);
    line(10, 34, 21, 34, _white, 3);
    line(29, 34, 40, 34, _white, 3);
    c.restore();
    for (final r in [7.0, 16.0, 25.0]) {
      stroke(
          Path()
            ..addArc(Rect.fromCircle(center: const Offset(154, 59), radius: r),
                -.85, 1.7),
          _teal,
          4);
    }
    sparkle(30, 26, 10, _gold);
    sparkle(182, 88, 7, _mint);
  }
}
