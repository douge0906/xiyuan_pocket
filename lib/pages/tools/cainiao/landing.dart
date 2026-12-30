part of '../cainiao_page.dart';

class _CainiaoWelcome extends StatelessWidget {
  const _CainiaoWelcome({required this.notice, required this.onLogin});
  final String? notice;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _layout);

  Widget _layout(BuildContext context, BoxConstraints bounds) {
    final low = bounds.maxHeight < 460;
    final sideBySide = low && bounds.maxWidth >= 500;
    final stacked = low && !sideBySide;
    final t = context.tokens;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 24;
    // 三键导航占用的安全区比手势模式高。短窗口仍保留双行英文按钮与隐私说明。
    final tight = largeText && bounds.maxHeight < 280;
    final mini = tight && stacked;
    final compact = low ||
        largeText ||
        t.isAiry &&
            (MediaQuery.sizeOf(context).width < 360 ||
                MediaQuery.textScalerOf(context).scale(AppTheme.fontBody) > 17);
    final accent = t.isAiry ? t.ctaFill : context.actionColor;
    final illustration = ClipRRect(
      borderRadius: BorderRadius.circular(t.isAiry ? t.radiusLg : 24),
      child: AspectRatio(
        aspectRatio: compact ? 2.05 : 1.8,
        child: CustomPaint(
          painter: _StationSky(context.isDark),
          child: const FractionallySizedBox(
            heightFactor: .91,
            alignment: Alignment(0, -.4),
            child: FittedBox(
                child:
                    DeerArt(EmptyArtVariant.parcel, size: 224, scenery: false)),
          ),
        ),
      ),
    );
    final intro = Padding(
      padding: t.isAiry
          ? const EdgeInsets.fromLTRB(16, 8, 16, 0)
          : const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(children: [
        // 分屏时为按钮及本机存储说明留出空间，插画保持比例。
        if (stacked)
          ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .30),
              child: illustration)
        else
          illustration,
        if (!tight && (!stacked || !largeText)) ...[
          SizedBox(height: compact ? 12 : 22),
          if (!largeText && !low) ...[
            Text(S.tr('小鹿陪你取快递'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.textPrimary,
                    fontSize: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
          ],
          Text(S.tr(compact ? '登录淘宝查看本人包裹' : '登录淘宝，查看你名下的驿站包裹'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  height: 1.5,
                  fontWeight: largeText ? FontWeight.w600 : null,
                  color:
                      largeText ? context.textPrimary : context.textSecondary)),
        ],
      ]),
    );
    final margin = t.isAiry ? 16.0 : 20.0;
    final features = Padding(
      padding: EdgeInsets.fromLTRB(margin, compact ? 14 : 24, margin, 22),
      child: AppCard(
        radius: AppTheme.radiusLg,
        padding: EdgeInsets.all(compact ? 14 : 18),
        child: Column(children: [
          _WelcomeFeature(
              icon: Icons.inventory_2_outlined,
              color: t.isAiry ? t.actionInk : const Color(0xFF7541E4),
              title: S.tr('按驿站取件'),
              detail: S.tr(compact ? '按站点分组，轻点复制取件码' : '按站点分组，轻点就能复制取件码')),
          SizedBox(height: compact ? 14 : 20),
          _WelcomeFeature(
              icon: Icons.image_outlined,
              color: t.isAiry ? t.success : const Color(0xFF138779),
              title: S.tr('查看入库照片'),
              detail: S.tr('点开放大，核对包裹外观')),
          SizedBox(height: compact ? 14 : 20),
          _WelcomeFeature(
              icon: Icons.qr_code_scanner_rounded,
              color: t.isAiry ? t.warning : const Color(0xFFCE6B10),
              title: S.tr('出示身份码'),
              detail: S.tr('条形码和二维码随时切换')),
        ]),
      ),
    );
    final footer = Padding(
      padding: EdgeInsets.fromLTRB(
          margin, tight ? 2 : 8, margin, tight ? 6 : margin),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (notice != null) ...[
          Text(S.tr(notice!),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: context.warningColor, fontSize: AppTheme.fontBody)),
          const SizedBox(height: 10),
        ],
        SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onLogin,
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 54),
                  padding: EdgeInsets.symmetric(
                      horizontal: 14, vertical: tight ? 6 : 14),
                  backgroundColor: accent,
                  foregroundColor: t.isAiry
                      ? t.ctaForeground
                      : AppTheme.foregroundOn(accent),
                  shape: RoundedRectangleBorder(
                      borderRadius: AppTheme.radiusMdAll)),
              child: Text(S.tr('用淘宝账号登录'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w700)),
            )),
        SizedBox(
            height: tight
                ? 4
                : compact
                    ? 10
                    : 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (mini)
            const DeerArt(EmptyArtVariant.parcel, size: 44, scenery: false)
          else
            Icon(Icons.verified_user_outlined,
                size: 15, color: context.textSecondary),
          const SizedBox(width: 5),
          Flexible(
              child: Text(S.tr(compact ? '登录态仅保存在本机' : '直连淘宝与菜鸟 · 登录态仅保存在本机'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      height: tight ? 1.25 : null,
                      color: context.textSecondary))),
        ]),
      ]),
    );
    // 可用高度变小时，避免让插画把登录按钮挤出首屏。
    final scrollTogether = low || largeText;
    return Center(
        child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: sideBySide ? 800 : 520),
            child: scrollTogether
                ? SingleChildScrollView(
                    child: Column(children: [
                    if (sideBySide)
                      Row(children: [
                        Expanded(flex: tight ? 1 : 4, child: intro),
                        Expanded(flex: tight ? 2 : 5, child: footer),
                      ])
                    else ...[
                      if (!mini) intro,
                      footer,
                    ],
                    features,
                  ]))
                : Column(children: [
                    Expanded(
                        child: SingleChildScrollView(
                            child: Column(children: [intro, features]))),
                    footer,
                  ])));
  }
}

class _WelcomeFeature extends StatelessWidget {
  const _WelcomeFeature(
      {required this.icon,
      required this.color,
      required this.title,
      required this.detail});
  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final ink = context.isDark && !context.tokens.isAiry
        ? Color.lerp(color, Colors.white, .45)!
        : color;
    return Row(children: [
      Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
              color: ink.withValues(alpha: context.isDark ? .16 : .1),
              borderRadius: BorderRadius.circular(14)),
          child: Icon(icon, size: 23, color: ink)),
      const SizedBox(width: 14),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: TextStyle(
                fontSize: AppTheme.fontTitle,
                fontWeight: FontWeight.w700,
                color: context.textPrimary)),
        const SizedBox(height: 3),
        Text(detail,
            style: TextStyle(
                fontSize: AppTheme.fontSmall,
                height: 1.4,
                color: context.textSecondary)),
      ])),
    ]);
  }
}

/// 站点插画跟随日夜模式。绘制在固定比例画布内，避免图像遮住标题或登录按钮。
class _StationSky extends CustomPainter {
  const _StationSky(this.night);
  final bool night;

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 360, size.height / 200);
    const bounds = Rect.fromLTWH(0, 0, 360, 200);
    c.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: night
                ? const [Color(0xff222144), Color(0xff534789)]
                : const [
                    Color(0xffdbd6ff),
                    Color(0xffedeaff),
                    Color(0xffffecd9)
                  ],
          ).createShader(bounds));
    void fill(Path p, Color color) => c.drawPath(p, Paint()..color = color);
    void disc(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, Paint()..color = color);
    void rect(double x, double y, double w, double h, double r, Color color) =>
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
            Paint()..color = color);
    const white = Color(0xfffffdf6);
    const gold = Color(0xffffcd63);
    final fog = night ? const Color(0xff6d6298) : white;
    final distant = night ? const Color(0xff625797) : const Color(0xffcec8fa);
    final hill = night ? const Color(0xff4e447f) : const Color(0xffbfb5f4);
    final base = night ? const Color(0xff383164) : const Color(0xff9987e9);
    final window = night ? gold : white;
    if (night) {
      c.drawPath(
          Path.combine(
              PathOperation.difference,
              Path()
                ..addOval(
                    Rect.fromCircle(center: const Offset(62, 55), radius: 23)),
              Path()
                ..addOval(
                    Rect.fromCircle(center: const Offset(71, 46), radius: 22))),
          Paint()..color = const Color(0xffffda8a));
    } else {
      disc(62, 58, 31, const Color(0x40ffffff));
      disc(62, 58, 24, gold);
    }
    void cloud(double x, double y, double s) {
      c.save();
      c.translate(x, y);
      c.scale(s);
      disc(14, 0, 10, fog);
      disc(32, -6, 16, fog);
      disc(50, -1, 11, fog);
      rect(0, 0, 68, 10, 5, fog);
      c.restore();
    }

    cloud(-10, 76, .92);
    cloud(271, 73, .66);
    cloud(320, 63, .99);
    // 建筑剪影，窗格和钟楼。
    rect(0, 128, 50, 48, 2, distant);
    rect(36, 112, 78, 52, 3, distant);
    rect(45, 106, 57, 12, 3, distant);
    for (var i = 0; i < 6; i++) {
      for (var j = 0; j < 3; j++) {
        rect(44 + i * 11, 120 + j * 10, 6, 5, 1, window);
      }
    }
    rect(65, 93, 22, 60, 2, hill);
    rect(62, 91, 28, 4, 2, base);
    fill(
        Path()
          ..moveTo(64, 91)
          ..lineTo(76, 80)
          ..lineTo(88, 91),
        hill);
    disc(76, 103, 7, white);
    fill(
        Path()
          ..moveTo(75, 98)
          ..lineTo(77, 98)
          ..lineTo(77, 102)
          ..lineTo(81, 102)
          ..lineTo(81, 104)
          ..lineTo(75, 104),
        base);
    for (final x in [268.0, 298.0, 328.0]) {
      final y = x == 298 ? 98.0 : 112.0;
      rect(x, y, 30, 52, 3, distant);
      for (var i = 0; i < 2; i++) {
        for (var j = 0; j < 3; j++) {
          rect(x + 5 + i * 12, y + 7 + j * 10, 7, 5, 1, window);
        }
      }
    }
    fill(
        Path()
          ..moveTo(0, 128)
          ..quadraticBezierTo(80, 118, 180, 180)
          ..quadraticBezierTo(260, 115, 360, 122)
          ..lineTo(360, 200)
          ..lineTo(0, 200),
        hill);
    fill(
        Path()
          ..moveTo(0, 148)
          ..quadraticBezierTo(112, 132, 186, 179)
          ..quadraticBezierTo(280, 123, 360, 151)
          ..lineTo(360, 200)
          ..lineTo(0, 200),
        base);
    void tree(double x, double y, double s, Color color) {
      c.save();
      c.translate(x, y);
      c.scale(s);
      rect(-3, -25, 6, 25, 3, const Color(0xff52409b));
      rect(-14, -68, 28, 59, 14, color);
      rect(-6, -54, 4, 26, 2, const Color(0x55ffffff));
      c.restore();
    }

    tree(24, 163, 1.08, const Color(0xff5caaad));
    tree(46, 169, .72, const Color(0xff88dbc5));
    tree(305, 159, .7, const Color(0xff5a9fa3));
    tree(336, 170, 1.1, const Color(0xff81d3bc));
    fill(
        Path()
          ..moveTo(0, 172)
          ..quadraticBezierTo(174, 143, 360, 171)
          ..lineTo(360, 200)
          ..lineTo(0, 200),
        night ? const Color(0xff483b78) : const Color(0xffcebefb));
    c.drawOval(const Rect.fromLTWH(73, 168, 221, 17),
        Paint()..color = const Color(0x365138ad));
    void package(double x, double y, double w, double h, Color color) {
      rect(x, y, w, h, 4, color);
      rect(x - 1, y, w + 2, 7, 1.5, Color.lerp(color, white, .3)!);
      rect(x + w * .39, y, w * .22, 13, 1, white);
      rect(x + 6, y + h - 11, 12, 6, 1, white);
    }

    package(64, 148, 43, 30, const Color(0xffe99050));
    package(80, 124, 32, 24, const Color(0xfffdba62));
    package(249, 145, 48, 33, const Color(0xffffb75a));
    package(242, 121, 35, 24, const Color(0xff62bfa7));
    // 纸飞机和虚线路径。
    final flight = Path()
      ..moveTo(247, 83)
      ..cubicTo(281, 85, 286, 25, 264, 45)
      ..cubicTo(247, 65, 285, 66, 312, 26);
    for (final track in flight.computeMetrics()) {
      for (double d = 0; d < track.length; d += 8) {
        c.drawPath(
            track.extractPath(d, d + 3.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8
              ..strokeCap = StrokeCap.round
              ..color = night ? white : const Color(0xff9470df));
      }
    }
    fill(
        Path()
          ..moveTo(290, 24)
          ..lineTo(332, 12)
          ..lineTo(318, 45)
          ..lineTo(310, 31),
        white);
    fill(
        Path()
          ..moveTo(306, 29)
          ..lineTo(332, 12)
          ..lineTo(311, 33)
          ..lineTo(305, 39),
        const Color(0xffa49ae9));
    for (final o in const [
      Offset(108, 32),
      Offset(261, 21),
      Offset(298, 94),
      Offset(113, 93)
    ]) {
      final x = o.dx, y = o.dy;
      fill(
          Path()
            ..moveTo(x, y - 8)
            ..quadraticBezierTo(x + 1, y - 1, x + 6, y)
            ..quadraticBezierTo(x + 1, y + 1, x, y + 8)
            ..quadraticBezierTo(x - 1, y + 1, x - 6, y)
            ..quadraticBezierTo(x - 1, y - 1, x, y - 8),
          night ? gold : white);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_StationSky oldDelegate) => night != oldDelegate.night;
}
