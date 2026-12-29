part of 'deer_art.dart';

/// 小鹿手上的道具和页面内容一一对应。背景与前景独立于空状态插图。
enum CampusScene {
  home(EmptyArtVariant.book),
  profile(EmptyArtVariant.identity),
  login(EmptyArtVariant.lock),
  services(EmptyArtVariant.search),
  grades(EmptyArtVariant.report),
  card(EmptyArtVariant.wallet);

  const CampusScene(this.prop);
  final EmptyArtVariant prop;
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
    final shade = scene == CampusScene.card ? _teal : _violet;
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
    }

    c.save();
    c.translate(36, 0);
    c.scale(.8);
    draw(scene.prop, false);
    c.restore();

    if (scene == CampusScene.grades) {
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
