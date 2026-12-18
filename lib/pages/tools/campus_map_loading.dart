import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/ui_prefs.dart';
import '../../theme/app_theme.dart';

/// 只重绘路线插画，不刷新下层地图，也不等待动画播完。
class CampusMapLoading extends StatefulWidget {
  const CampusMapLoading({super.key, required this.slow, required this.retry});
  final bool slow;
  final VoidCallback retry;

  @override
  State<CampusMapLoading> createState() => _CampusMapLoadingState();
}

class _CampusMapLoadingState extends State<CampusMapLoading>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || UiPrefs.motionOff) {
      _phase.stop();
      _phase.value = .8;
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: context.scaffoldColor,
        child: Center(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            RepaintBoundary(
                child: CustomPaint(
              size: const Size(180, 128),
              painter: _RoutePainter(
                  _phase, Theme.of(context).brightness == Brightness.dark),
            )),
            const SizedBox(height: 18),
            Text(S.tr('正在加载校园地图'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: AppTheme.fontTitle,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary)),
            if (widget.slow) ...[
              const SizedBox(height: 10),
              Text(S.tr('地图仍在加载，首次打开可能需要多等一会儿'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondary)),
              TextButton(onPressed: widget.retry, child: Text(S.tr('重新加载'))),
            ],
          ]),
        )),
      );
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.phase, this.dark) : super(repaint: phase);
  final Animation<double> phase;
  final bool dark;
  static final _map = Path()
    ..moveTo(24, 40)
    ..lineTo(68, 29)
    ..lineTo(109, 42)
    ..lineTo(154, 32)
    ..lineTo(169, 98)
    ..lineTo(113, 112)
    ..lineTo(66, 99)
    ..lineTo(10, 112)
    ..close();
  static final _route = (Path()
        ..moveTo(40, 86)
        ..lineTo(46, 65)
        ..lineTo(67, 60)
        ..lineTo(92, 68)
        ..lineTo(93, 81)
        ..lineTo(111, 86)
        ..lineTo(137, 79)
        ..lineTo(134, 58))
      .computeMetrics()
      .first;
  static final _pin = Path()
    ..moveTo(0, 0)
    ..cubicTo(-4, -5, -16, -16, -16, -26)
    ..arcToPoint(const Offset(16, -26), radius: const Radius.circular(16))
    ..cubicTo(16, -16, 4, -5, 0, 0)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase.value;
    final paint = Paint();
    final line = dark ? const Color(0xfface3ff) : const Color(0xff3560d9);
    final paper = dark ? const Color(0xff345463) : const Color(0xffccf1df);
    canvas.drawShadow(_map, const Color(0x55325a72), 6, false);
    canvas.drawPath(_map, paint..color = paper);
    canvas.save();
    canvas.clipPath(_map);
    canvas.drawPath(
        Path()
          ..moveTo(68, 29)
          ..lineTo(66, 99)
          ..lineTo(113, 112)
          ..lineTo(109, 42)
          ..close(),
        paint..color = const Color(0x200d5892));
    canvas.drawPath(
        Path()
          ..moveTo(8, 34)
          ..quadraticBezierTo(26, 68, 72, 80)
          ..quadraticBezierTo(112, 90, 105, 118),
        paint
          ..style = PaintingStyle.stroke
          ..color = dark ? const Color(0xff376fa4) : const Color(0xff88d4f2)
          ..strokeWidth = 11);
    canvas.drawPath(
        Path()
          ..moveTo(10, 74)
          ..lineTo(67, 60)
          ..lineTo(110, 74)
          ..lineTo(168, 60)
          ..moveTo(34, 112)
          ..lineTo(58, 27)
          ..moveTo(90, 32)
          ..lineTo(95, 117)
          ..moveTo(129, 32)
          ..lineTo(142, 110)
          ..moveTo(88, 79)
          ..lineTo(111, 86)
          ..lineTo(166, 71),
        paint
          ..strokeWidth = 9
          ..color = dark ? const Color(0xff637e89) : Colors.white);
    canvas.restore();
    final distance =
        _route.length * Curves.easeInOut.transform((t / .76).clamp(0, 1));
    canvas.drawPath(
        _route.extractPath(0, distance),
        paint
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = line.withValues(alpha: (1 - t).clamp(0, .12) / .12));
    paint.style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(40, 86), 7, paint..color = line);
    canvas.drawCircle(const Offset(40, 86), 3.5, paint..color = Colors.white);
    final dot = _route.getTangentForOffset(distance)!.position;
    canvas.drawCircle(dot, 10, paint..color = line.withValues(alpha: .17));
    canvas.drawCircle(dot, 4.5, paint..color = line);
    canvas.save();
    canvas.translate(134, 56 - 5 * math.sin(math.pi * t));
    canvas.drawPath(_pin, paint..color = const Color(0xfffa695d));
    canvas.drawCircle(const Offset(0, -26), 6, paint..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoutePainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.phase != phase;
}
