import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'app_card.dart';
import 'deer_art.dart';

/// 左边始终留给可缩放的正文，右边是一整幅等比缩放的桌面插画。
class StudyCover extends StatelessWidget {
  const StudyCover({
    super.key,
    required this.variant,
    required this.title,
    required this.detail,
    this.progress,
    this.warning = false,
    this.action,
  });

  final EmptyArtVariant variant;
  final String title;
  final String detail;
  final double? progress;
  final bool warning;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final notes = variant == EmptyArtVariant.note;
    final ink = warning
        ? context.dangerColor
        : variant == EmptyArtVariant.done
            ? context.successColor
            : notes
                ? _DeskPainter.apricot
                : _DeskPainter.violet;
    final bg = context.cardColor;
    final dark = context.isDark;
    final t = context.tokens;
    final track = Color.lerp(ink, context.textPrimary, dark ? .42 : .18)!;
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              t.isAiry && !warning && !notes
                  ? t.heroFill
                  : Color.lerp(bg, ink, dark ? .10 : .07)!,
              Color.lerp(bg, ink, dark ? .27 : .20)!,
            ],
          ),
        ),
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(AppTheme.fontBody) > 17;
          final artWidth =
              (constraints.maxWidth * (narrow ? .36 : .43)).clamp(0.0, 164.0);
          return Row(children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    16, narrow ? 12 : 16, 8, narrow ? 12 : 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                            color: warning ? track : context.textPrimary,
                            fontSize: notes && !narrow
                                ? AppTheme.fontDisplay
                                : AppTheme.fontHeading,
                            fontWeight: FontWeight.w800,
                            height: 1.22,
                          )),
                      SizedBox(height: narrow ? 4 : 8),
                      Row(children: [
                        if (notes) ...[
                          Icon(Icons.phone_android_rounded,
                              size: 14, color: context.textSecondary),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                            child: Text(detail,
                                style: TextStyle(
                                  color: Color.lerp(context.textSecondary,
                                      context.textPrimary, .36),
                                  fontSize: AppTheme.fontSmall,
                                  fontWeight: FontWeight.w500,
                                ))),
                      ]),
                      if (progress != null) ...[
                        SizedBox(height: narrow ? 8 : 12),
                        ExcludeSemantics(
                            child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 5,
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                          color: track,
                          backgroundColor: track.withValues(alpha: .15),
                        )),
                      ],
                      if (action != null) ...[
                        const SizedBox(height: 4),
                        action!
                      ],
                    ]),
              ),
            ),
            ExcludeSemantics(
              child: SizedBox(
                width: artWidth,
                height: artWidth * .72,
                child: RepaintBoundary(
                  child: FittedBox(
                    child: CustomPaint(
                      painter: _DeskPainter(notes, dark),
                      child: SizedBox(
                        width: 160,
                        height: 115,
                        child: Center(
                            child: DeerArt(variant, size: 104, scenery: false)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

/// 记事本是横线纸、铅笔筒和绿植，备考桌是书堆和闹钟。
class _DeskPainter extends CustomPainter {
  const _DeskPainter(this.notes, this.dark);
  final bool notes;
  final bool dark;
  static const violet = Color(0xFF8058EE);
  static const apricot = Color(0xFFFAAC49);
  static const mint = Color(0xFF44BFA7);
  static const lilac = Color(0xFFAA96FF);
  static const pink = Color(0xFFFF7796);
  static const paper = Color(0xFFFFFCF4);
  static const indigo = Color(0xFF523B97);
  static const gold = Color(0xFFFFCB61);

  @override
  void paint(Canvas canvas, Size size) {
    void box(double x, double y, double w, double h, Color color,
        [double radius = 3]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), Radius.circular(radius)),
          Paint()..color = color);
    }

    void line(
        double x, double y, double x2, double y2, Color color, double width) {
      canvas.drawLine(
          Offset(x, y),
          Offset(x2, y2),
          Paint()
            ..color = color
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round);
    }

    void dot(double x, double y, double r, Color color) =>
        canvas.drawCircle(Offset(x, y), r, Paint()..color = color);

    final accent = notes ? apricot : lilac;
    dot(80, 58, 50, accent.withValues(alpha: .23));
    canvas.drawOval(const Rect.fromLTWH(8, 93, 144, 13),
        Paint()..color = indigo.withValues(alpha: dark ? .34 : .13));
    for (final (x, y, r) in [(129.0, 30.0, 7.0), (28.0, 27.0, 5.0)]) {
      canvas.drawPath(
          Path()
            ..moveTo(x, y - r)
            ..lineTo(x + r * .3, y - r * .3)
            ..lineTo(x + r, y)
            ..lineTo(x + r * .3, y + r * .3)
            ..lineTo(x, y + r)
            ..lineTo(x - r * .3, y + r * .3)
            ..lineTo(x - r, y)
            ..lineTo(x - r * .3, y - r * .3)
            ..close(),
          Paint()..color = notes ? pink : apricot);
    }
    dot(116, 16, 2.5, mint);
    dot(14, 48, 2, lilac);
    if (notes) {
      canvas.save();
      canvas.translate(31, 61);
      canvas.rotate(-.24);
      box(-13, -17, 31, 38, paper);
      box(-4, -19, 14, 5, gold, 1);
      for (final y in [-6.0, 1.0, 8.0]) {
        line(-7, y, 12, y, lilac, 1.6);
      }
      canvas.restore();
      line(25, 80, 25, 64, mint, 3);
      line(23, 74, 15, 68, mint, 7);
      line(27, 69, 34, 62, const Color(0xFF248E80), 7);
      box(16, 80, 19, 16, pink, 5);
      box(14, 77, 23, 6, paper);
      line(129, 79, 122, 54, apricot, 5);
      line(136, 79, 143, 59, violet, 5);
      line(132, 74, 132, 51, mint, 5);
      box(119, 72, 26, 25, lilac, 6);
      box(118, 71, 28, 6, violet);
      dot(132, 86, 4, paper);
    } else {
      for (final (x, y, color) in [
        (6.0, 87.0, lilac),
        (11.0, 77.0, mint),
        (5.0, 67.0, gold)
      ]) {
        box(x, y, 38, 10, color);
        box(x + 4, y + 2, 33, 6, paper);
      }
      line(16, 62, 28, 56, gold, 4);
      line(23, 50, 32, 48, pink, 4);
      line(125, 91, 122, 97, indigo, 3);
      line(140, 91, 143, 97, indigo, 3);
      line(121, 64, 117, 67, pink, 7);
      line(144, 64, 148, 67, pink, 7);
      dot(132.5, 80, 16, pink);
      dot(132.5, 80, 12.5, paper);
      line(132.5, 80, 132.5, 72, indigo, 2);
      line(132.5, 80, 139, 83, indigo, 2);
    }
  }

  @override
  bool shouldRepaint(_DeskPainter old) =>
      old.notes != notes || old.dark != dark;
}
