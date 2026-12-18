import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum DeerMood { complete, offline, exam, daily }

/// 复用锡小鹿原画。用于今日提醒、空状态与完成反馈。
class DeerState extends StatelessWidget {
  const DeerState(this.mood, {super.key, required this.size});
  final DeerMood mood;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (mood == DeerMood.daily) {
      return ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .28),
          child: DeerPortrait(size: size),
        ),
      );
    }
    final colors = Theme.of(context).colorScheme;
    final icon = switch (mood) {
      DeerMood.complete => Icons.check_rounded,
      DeerMood.offline => Icons.wifi_off_rounded,
      DeerMood.daily => Icons.notifications_rounded,
      DeerMood.exam => Icons.menu_book_rounded,
    };
    return ExcludeSemantics(
      child: SizedBox.square(
          dimension: size,
          child: Stack(
            children: [
              Positioned.fill(
                  right: size * .1,
                  bottom: size * .1,
                  child: Transform.rotate(
                      angle: mood == DeerMood.offline ? -.10 : .0,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(size * .30),
                          child: DeerPortrait(size: size)))),
              Positioned(
                  bottom: 1,
                  right: 1,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primaryContainer,
                          border: Border.all(color: colors.surface, width: 2)),
                      child: Padding(
                          padding: EdgeInsets.all(size * .07),
                          child: Icon(icon,
                              size: size * .26,
                              color: colors.onPrimaryContainer)))),
            ],
          )),
    );
  }
}

/// WebKit 的图片解码器可能只留下状态角标。按原图的 192 像素画布重绘轮廓。
class DeerPortrait extends StatelessWidget {
  const DeerPortrait({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final vector =
        CustomPaint(size: Size.square(size), painter: const _DeerPainter());
    if (kIsWeb) return vector;
    return Image.asset('assets/images/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => vector);
  }
}

/// 与应用图标共用锡小鹿的轮廓，在胸前捧一颗心。
class DeerHug extends StatelessWidget {
  const DeerHug({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
        child:
            CustomPaint(size: Size(106, 106), painter: _DeerPainter(hug: true)),
      );
}

class _DeerPainter extends CustomPainter {
  const _DeerPainter({this.hug = false});
  final bool hug;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 192, size.height / 192);
    const rect = Rect.fromLTWH(0, 0, 192, 192);
    if (hug) {
      canvas.translate(0, -17);
      canvas.clipRRect(RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 18, 192, 192), const Radius.circular(74)));
    } else {
      canvas.drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xffd4d0f9), Color(0xffe1d9ff)],
            ).createShader(rect));
    }
    final purple = Paint()..color = const Color(0xff5b22e4);
    canvas.drawPath(
        Path()
          ..moveTo(33, 192)
          ..quadraticBezierTo(17, 156, 39, 126)
          ..quadraticBezierTo(20, 113, 19, 96)
          ..quadraticBezierTo(39, 93, 56, 106)
          ..cubicTo(71, 86, 104, 80, 130, 92)
          ..quadraticBezierTo(146, 76, 168, 77)
          ..quadraticBezierTo(166, 96, 150, 108)
          ..quadraticBezierTo(174, 130, 175, 192)
          ..close(),
        purple);
    purple
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
        Path()
          ..moveTo(74, 102)
          ..lineTo(55, 62)
          ..lineTo(39, 52)
          ..moveTo(55, 62)
          ..lineTo(61, 46)
          ..moveTo(108, 91)
          ..lineTo(114, 54)
          ..lineTo(101, 41)
          ..moveTo(114, 54)
          ..lineTo(130, 41),
        purple);
    final eyes = Paint()
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xffddd6fc);
    canvas.drawLine(const Offset(62, 136), const Offset(63, 145), eyes);
    canvas.drawLine(const Offset(124, 127), const Offset(126, 136), eyes);
    if (hug) {
      final heart = Path()
        ..moveTo(99, 206)
        ..cubicTo(80, 194, 57, 174, 65, 159)
        ..cubicTo(71, 145, 91, 146, 99, 158)
        ..cubicTo(107, 144, 126, 144, 133, 158)
        ..cubicTo(142, 175, 116, 195, 99, 206);
      canvas.drawPath(heart, Paint()..color = const Color(0xffff7896));
      for (final sign in [-1, 1]) {
        canvas.drawLine(
            Offset(99 + sign * 43, 173),
            Offset(99 + sign * 28, 183),
            Paint()
              ..color = const Color(0xff926aff)
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 19);
      }
      canvas.drawCircle(
          const Offset(80, 160), 4, Paint()..color = const Color(0xffffd4de));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DeerPainter oldDelegate) => oldDelegate.hug != hug;
}
