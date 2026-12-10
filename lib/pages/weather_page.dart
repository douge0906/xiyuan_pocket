import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/ui_prefs.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/state_views.dart';
import '../widgets/weather_visuals.dart';

/// 完整天气页：大号当前天气 + 未来 24 小时 + 未来 7 天。
///
/// 入口是首页的天气简报卡；数据由 [WeatherService] 负责缓存与离线兜底。
/// 视觉上刻意留白，只让温度当主角，动效只有一次性的淡入。
class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key});

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage>
    with SingleTickerProviderStateMixin {
  WeatherSnapshot? _weather;
  bool _loading = true;
  bool _chartMode = false;
  late final AnimationController _fade;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    if (UiPrefs.motionOff) {
      _fade.value = 1;
    } else {
      _fade.forward();
    }
    _load();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _loading = true);
    final w = await WeatherService.load(force: force);
    if (!mounted) return;
    setState(() {
      _weather = w;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      body: _loading && w == null
          ? const SafeArea(child: LoadingState(rows: 6))
          : w == null
              ? SafeArea(child: _error(context))
              : RefreshIndicator(
                  onRefresh: () => _load(force: true),
                  edgeOffset: MediaQuery.paddingOf(context).top + 12,
                  child: ListView(
                    padding: EdgeInsets.zero,
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      _sky(context, w),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                        child: Column(
                          children: [
                            _reveal(0, _hours(context, w)),
                            const SizedBox(height: 20),
                            _reveal(1, _week(context, w)),
                            const SizedBox(height: 26),
                            _footer(context, w),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  // ---------------------------------------------------------------- 动效

  /// 一次性淡入 + 极小的上移；不循环、不缩放，尊重「减少动态效果」。
  Widget _reveal(int index, Widget child) {
    if (UiPrefs.motionOff) return child;
    final start = (index * .16).clamp(0.0, .5);
    final anim = CurvedAnimation(
      parent: _fade,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .035),
          end: Offset.zero,
        ).animate(anim),
        child: child,
      ),
    );
  }

  // ---------------------------------------------------------------- 顶部

  Widget _sky(BuildContext context, WeatherSnapshot w) {
    final top = MediaQuery.paddingOf(context).top;
    final tint = weatherTint(context, w.code);
    final isDark = context.isDark;
    final today = w.today;
    final desc = S.tr(WeatherService.describe(w.code));
    final skyTop = Color.alphaBlend(
      tint.withValues(alpha: isDark ? .30 : .16),
      context.surfaceColor,
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skyTop, context.scaffoldColor],
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, top + 6, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _circleButton(
                context,
                icon: Icons.arrow_back_rounded,
                label: S.tr('返回'),
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 10),
              Icon(Icons.location_on_rounded,
                  size: 15, color: context.textSecondary),
              const SizedBox(width: 4),
              Text(
                S.tr('无锡'),
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary,
                ),
              ),
              const Spacer(),
              _circleButton(
                context,
                icon: Icons.refresh_rounded,
                label: S.tr('刷新'),
                onTap: () => _load(force: true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 这一页唯一的主角。84 是一次性的 hero 字号，不进入文本层级。
                    Text(
                      '${w.temp.round()}°',
                      style: TextStyle(
                        fontSize: 84,
                        fontWeight: FontWeight.w200,
                        height: .94,
                        letterSpacing: -3,
                        color: context.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$desc · ${S.trArgs('体感 {t}°', {'t': w.feelsLike.round().toString()})}',
                      style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w500,
                        color: context.textPrimary,
                      ),
                    ),
                    if (today != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        S.trArgs('最低 {l}° · 最高 {h}°', {
                          'l': today.low.round().toString(),
                          'h': today.high.round().toString(),
                        }),
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              WeatherGlyph(
                code: w.code,
                isDay: w.isDay,
                size: 96,
                color: tint,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pill(
                context,
                icon: Icons.water_drop_outlined,
                text: S.trArgs('湿度 {n}%', {'n': w.humidity.toString()}),
                tint: AppTheme.info,
              ),
              _pill(
                context,
                icon: Icons.air_rounded,
                text: '${S.tr('风速')} ${w.wind.round()} km/h',
                tint: AppTheme.primaryColor,
              ),
              if (today?.rainChance != null)
                _pill(
                  context,
                  icon: Icons.umbrella_outlined,
                  text: S.trArgs(
                      '降水 {n}%', {'n': today!.rainChance.toString()}),
                  tint: AppTheme.info,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _circleButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: context.surfaceColor.withValues(alpha: .55),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: label,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 19, color: context.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _pill(
    BuildContext context, {
    required IconData icon,
    required String text,
    required Color tint,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.surfaceColor.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.borderColor.withValues(alpha: .7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: tint),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: context.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 卡片

  Widget _card(BuildContext context, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.borderColor),
        boxShadow: AppTheme.cardShadowFor(context.isDark),
      ),
      child: child,
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: AppTheme.fontSmall,
        fontWeight: FontWeight.w600,
        letterSpacing: .2,
        color: context.textTertiary,
      ),
    );
  }

  // ---------------------------------------------------------------- 24 小时

  Widget _hours(BuildContext context, WeatherSnapshot w) {
    final now = WeatherService.nowWuxi;
    // h.time 是按无锡墙上时间解析的，这里也用同口径的「现在」比较。
    final wallNow =
        DateTime(now.year, now.month, now.day, now.hour, now.minute);
    final list = w.hours
        .where((h) => !h.time
            .isBefore(wallNow.subtract(const Duration(minutes: 30))))
        .take(24)
        .toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel(context, S.tr('未来 24 小时')),
          const SizedBox(height: 10),
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(width: 2),
              itemBuilder: (context, i) {
                final h = list[i];
                // 只在真的是当前小时时才写「现在」；数据滞后时显示小时数更诚实。
                final isNow = h.time.year == now.year &&
                    h.time.month == now.month &&
                    h.time.day == now.day &&
                    h.time.hour == now.hour;
                final day = h.time.hour >= 6 && h.time.hour < 18;
                return Container(
                  width: 46,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: isNow
                        ? AppTheme.primaryColor.withValues(alpha: .08)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isNow ? S.tr('现在') : '${h.time.hour} 时',
                        style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: isNow
                              ? AppTheme.primaryColor
                              : context.textTertiary,
                        ),
                      ),
                      WeatherGlyph(
                        code: h.code,
                        isDay: day,
                        size: 18,
                        color: isNow
                            ? AppTheme.primaryColor
                            : weatherTint(context, h.code),
                      ),
                      Text(
                        '${h.temp.round()}°',
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      Text(
                        h.rainChance == null ? '--' : '${h.rainChance}%',
                        style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: AppTheme.info.withValues(alpha: .9),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 7 天

  Widget _week(BuildContext context, WeatherSnapshot w) {
    if (w.days.isEmpty) return const SizedBox.shrink();
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _sectionLabel(context, S.tr('未来 7 天')),
              const Spacer(),
              _segmented(context),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: UiPrefs.dur(const Duration(milliseconds: 200)),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: _chartMode
                ? _weekChart(context, w)
                : _weekList(context, w),
          ),
        ],
      ),
    );
  }

  Widget _segmented(BuildContext context) {
    Widget item(String label, bool on, VoidCallback onTap) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: on ? context.surfaceColor : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: on ? AppTheme.cardShadowFor(context.isDark) : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? context.textPrimary : context.textTertiary,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.scaffoldColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(S.tr('列表'), !_chartMode,
              () => setState(() => _chartMode = false)),
          item(S.tr('折线'), _chartMode,
              () => setState(() => _chartMode = true)),
        ],
      ),
    );
  }

  Widget _weekList(BuildContext context, WeatherSnapshot w) {
    return Column(
      key: const ValueKey('week-list'),
      children: [
        for (int i = 0; i < w.days.length; i++) ...[
          if (i > 0) Divider(height: 1, color: context.borderColor),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Text(
                    '${w.days[i].date.month}/${w.days[i].date.day}',
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary,
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    i == 0 ? S.tr('今天') : _weekday(w.days[i].date),
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: i == 0
                          ? AppTheme.primaryColor
                          : context.textTertiary,
                    ),
                  ),
                ),
                WeatherGlyph(
                  code: w.days[i].code,
                  size: 20,
                  color: weatherTint(context, w.days[i].code),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.tr(WeatherService.describe(w.days[i].code)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textSecondary,
                    ),
                  ),
                ),
                if (w.days[i].rainChance != null)
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${w.days[i].rainChance}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: AppTheme.fontCaption,
                        color: AppTheme.info,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                // 最低温在左、最高温在右，与系统天气的读法一致。
                SizedBox(
                  width: 62,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        '${w.days[i].low.round()}°',
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textSecondary,
                        ),
                      ),
                      Text(
                        ' / ',
                        style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary,
                        ),
                      ),
                      Text(
                        '${w.days[i].high.round()}°',
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _weekChart(BuildContext context, WeatherSnapshot w) {
    final days = w.days.take(7).toList();
    return Padding(
      key: const ValueKey('week-chart'),
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _legendDot(context, AppTheme.primaryColor, S.tr('最高')),
              const SizedBox(width: 12),
              _legendDot(context, AppTheme.info, S.tr('最低')),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 150,
            width: double.infinity,
            child: CustomPaint(
              painter: _WeekChartPainter(
                days: days,
                labels: [
                  for (int i = 0; i < days.length; i++)
                    i == 0 ? S.tr('今天') : _weekday(days[i].date)
                ],
                high: AppTheme.primaryColor,
                low: AppTheme.info,
                grid: context.borderColor.withValues(alpha: .6),
                text: context.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(BuildContext context, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontCaption,
            color: context.textTertiary,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 其它

  Widget _error(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 48, color: context.textTertiary),
            const SizedBox(height: 12),
            Text(
              S.tr('天气暂时拿不到，检查网络后重试'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontBody,
                color: context.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _load(force: true),
              child: Text(S.tr('重试')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, WeatherSnapshot w) {
    final t = w.updatedWuxi;
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Column(
      children: [
        Text(
          S.trArgs('更新于 {t}', {'t': hm}) +
              (w.isStale ? ' · ${S.tr('离线数据')}' : ''),
          style: TextStyle(
            fontSize: AppTheme.fontCaption,
            color: context.textTertiary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          S.tr('天气数据来自 Open-Meteo'),
          style: TextStyle(
            fontSize: AppTheme.fontCaption,
            color: context.textTertiary,
          ),
        ),
      ],
    );
  }

  static const List<String> _weekdayNames = [
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  String _weekday(DateTime d) => S.tr(_weekdayNames[d.weekday - 1]);
}

/// 7 天最高/最低温折线。只用两条线、圆点和网格，不加面积和阴影。
class _WeekChartPainter extends CustomPainter {
  _WeekChartPainter({
    required this.days,
    required this.labels,
    required this.high,
    required this.low,
    required this.grid,
    required this.text,
  });

  final List<WeatherDay> days;
  final List<String> labels;
  final Color high;
  final Color low;
  final Color grid;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    const bottom = 26.0;
    const topPad = 8.0;
    final h = size.height - bottom - topPad;
    final minT = days.map((d) => d.low).reduce(math.min);
    final maxT = days.map((d) => d.high).reduce(math.max);
    final span = math.max(1.0, maxT - minT);
    double x(int i) =>
        days.length == 1 ? size.width / 2 : size.width * i / (days.length - 1);
    double y(double t) => topPad + h - (t - minT) / span * h;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final yy = topPad + h * i / 2;
      canvas.drawLine(Offset(0, yy), Offset(size.width, yy), gridPaint);
    }

    void series(double Function(WeatherDay) value, Color color) {
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final dots = Paint()..color = color;
      final path = Path();
      for (var i = 0; i < days.length; i++) {
        final o = Offset(x(i), y(value(days[i])));
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(path, line);
      for (var i = 0; i < days.length; i++) {
        canvas.drawCircle(Offset(x(i), y(value(days[i]))), 3, dots);
      }
    }

    series((d) => d.high, high);
    series((d) => d.low, low);

    for (var i = 0; i < days.length; i++) {
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(fontSize: AppTheme.fontCaption, color: text),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x(i) - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(dx, size.height - tp.height - 2));
    }
  }

  @override
  bool shouldRepaint(covariant _WeekChartPainter old) =>
      old.days != days ||
      old.labels != labels ||
      old.high != high ||
      old.low != low ||
      old.grid != grid ||
      old.text != text;
}
