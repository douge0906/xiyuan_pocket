import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_locale.dart';
import '../services/ui_prefs.dart';
import '../services/weather_service.dart';
import '../services/weather_advice.dart';
import 'weather_settings_page.dart';
import '../widgets/deer_art.dart';
import '../theme/app_theme.dart';
import '../widgets/state_views.dart';
import '../widgets/weather_feed.dart';
import '../widgets/weather_source.dart';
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
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        WeatherFeed<WeatherPage> {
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
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _settings() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const WeatherSettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final w = weather;
    if (w == null) {
      return Scaffold(
        appBar: AppBar(actions: [
          IconButton(
              onPressed: _settings,
              tooltip: S.tr('天气设置'),
              icon: const Icon(Icons.settings_outlined))
        ]),
        body: SafeArea(
            child:
                weatherLoading ? const LoadingState(rows: 6) : _error(context)),
      );
    }
    final advice = w.isStale ? <String>[] : weatherAdvice(w);
    final sky = skyColors(w.code, w.isDay);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: w.isDay ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Theme(
        data: w.isDay ? AppTheme.lightTheme : AppTheme.darkTheme,
        child: Builder(
            builder: (context) => Scaffold(
                  backgroundColor: sky.colors.last,
                  body: DecoratedBox(
                    decoration: BoxDecoration(gradient: sky),
                    child: RefreshIndicator(
                      onRefresh: () => loadWeather(force: true),
                      edgeOffset: MediaQuery.paddingOf(context).top + 12,
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(16, 0, 16,
                            32 + MediaQuery.paddingOf(context).bottom),
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          _sky(context, w),
                          for (final a in w.alerts) _warning(context, w, a),
                          if (advice.isNotEmpty)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: _card(context,
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(children: [
                                            Icon(
                                                Icons.tips_and_updates_outlined,
                                                size: 18,
                                                color: context.textSecondary),
                                            const SizedBox(width: 8),
                                            Expanded(
                                                child: _sectionLabel(
                                                    context, S.tr('校园生活提醒'))),
                                          ]),
                                          for (final tip in advice)
                                            Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 6),
                                                child: Text(S.tr(tip),
                                                    style: TextStyle(
                                                        color: context
                                                            .textPrimary))),
                                        ]))),
                          if (!w.isStale && w.upcomingRain.isNotEmpty)
                            _rain(context, w),
                          _reveal(0, _hours(context, w)),
                          const SizedBox(height: 16),
                          _reveal(1, _week(context, w)),
                          const SizedBox(height: 24),
                          if (w.recent(w.air, 7200)) _air(context, w, w.air!),
                          _footer(context, w),
                        ],
                      ),
                    ),
                  ),
                )),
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
    final today = w.today;
    final desc = S.tr(WeatherService.describe(w.code));

    return Padding(
      padding: EdgeInsets.fromLTRB(4, top + 6, 4, 20),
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
              Expanded(
                  child: Text(
                S.tr('无锡学院附近'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary,
                ),
              )),
              _circleButton(context,
                  icon: Icons.settings_outlined,
                  label: S.tr('天气设置'),
                  onTap: _settings),
              const SizedBox(width: 6),
              _circleButton(
                context,
                icon: Icons.refresh_rounded,
                label: S.tr('刷新'),
                onTap: () => loadWeather(force: true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
              builder: (context, constraints) => Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 这一页唯一的主角。84 是一次性的 hero 字号，不进入文本层级。
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${w.temp.round()}°',
                                  style: TextStyle(
                                    fontSize: 84,
                                    fontWeight: FontWeight.w200,
                                    height: .94,
                                    letterSpacing: -3,
                                    color: context.textPrimary,
                                  ),
                                )),
                            const SizedBox(height: 8),
                            Text(
                              '$desc · ${S.trArgs('体感 {t}°', {
                                    't': w.feelsLike.round().toString()
                                  })}',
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
                                  'l': today.low?.round().toString() ?? '—',
                                  'h': today.high?.round().toString() ?? '—',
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
                      SizedBox(
                        width: math.min(212, constraints.maxWidth * .50),
                        child: DeerWeatherScene(
                            code: w.code, isDay: w.isDay, temperature: w.temp),
                      ),
                    ],
                  )),
          const SizedBox(height: 8),
          Text(
            [
              if (w.isStale) S.tr('离线数据'),
              S.tr(w.source == '和风天气'
                  ? (w.sourceMode == 'hourly' ? '校区逐时估算' : '校区网格实况')
                  : w.observed
                      ? '无锡站实况'
                      : w.campusForecast
                          ? '校区气温估算'
                          : '无锡气温估算'),
              w.updateLabel,
            ].join(' · '),
            style: TextStyle(
                fontSize: AppTheme.fontCaption, color: context.textSecondary),
          ),
          WeatherSource(w),
          const SizedBox(height: 12),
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
                tint: context.textPrimary,
              ),
              if (today?.rainChance != null)
                _pill(
                  context,
                  icon: Icons.umbrella_outlined,
                  text:
                      S.trArgs('降水 {n}%', {'n': today!.rainChance.toString()}),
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
      color: Colors.white.withValues(alpha: context.isDark ? .11 : .52),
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
        color: Colors.white.withValues(alpha: context.isDark ? .11 : .52),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.borderColor.withValues(alpha: .7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon,
              size: 13, color: context.isDark ? context.textPrimary : tint),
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
        color: context.isDark
            ? context.surfaceColor.withValues(alpha: .38)
            : Colors.white.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(
            color: Colors.white.withValues(alpha: context.isDark ? .14 : .64)),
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
        color: context.textSecondary,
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
        .where((h) =>
            !h.time.isBefore(wallNow.subtract(const Duration(minutes: 30))))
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
            height: 48 + MediaQuery.textScalerOf(context).scale(60),
            child: LayoutBuilder(builder: (context, constraints) {
              // 按可用宽度放下完整的小时列，避免最右一列的数字被切掉。
              final width =
                  MediaQuery.textScalerOf(context).scale(56).clamp(56.0, 150.0);
              final count = math.max(1, (constraints.maxWidth / width).floor());
              return ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: list.length,
                itemExtent: constraints.maxWidth / count,
                itemBuilder: (context, i) {
                  final h = list[i];
                  // 只在真的是当前小时时才写「现在」；数据滞后时显示小时数更诚实。
                  final isNow = h.time.year == now.year &&
                      h.time.month == now.month &&
                      h.time.day == now.day &&
                      h.time.hour == now.hour;
                  final day = isNow
                      ? w.isDay
                      : h.isDay ?? (h.time.hour >= 6 && h.time.hour < 18);
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: isNow
                          ? context.textPrimary.withValues(alpha: .08)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          maxLines: 1,
                          isNow ? S.tr('现在') : '${h.time.hour} 时',
                          style: TextStyle(
                            fontSize: AppTheme.fontCaption,
                            color: isNow
                                ? context.textPrimary
                                : context.textTertiary,
                          ),
                        ),
                        WeatherGlyph(
                          code: isNow ? w.code : h.code,
                          isDay: day,
                          size: 18,
                          color: isNow
                              ? context.textPrimary
                              : weatherTint(context, h.code, isDay: day),
                        ),
                        Text(
                          maxLines: 1,
                          '${(isNow ? w.temp : h.temp).round()}°',
                          style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary,
                          ),
                        ),
                        Text(
                          maxLines: 1,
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
              );
            }),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 7 天

  Widget _week(BuildContext context, WeatherSnapshot w) {
    if (w.forecast.isEmpty) return const SizedBox.shrink();
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            spacing: 6,
            children: [
              _sectionLabel(context, S.tr('未来 7 天')),
              _segmented(context),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: UiPrefs.dur(const Duration(milliseconds: 200)),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: _chartMode ? _weekChart(context, w) : _weekList(context, w),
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
        color: context.textPrimary.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(S.tr('列表'), !_chartMode,
              () => setState(() => _chartMode = false)),
          item(S.tr('折线'), _chartMode, () => setState(() => _chartMode = true)),
        ],
      ),
    );
  }

  Widget _weekList(BuildContext context, WeatherSnapshot w) {
    final days = w.forecast;
    return Column(
      key: const ValueKey('week-list'),
      children: [
        for (int i = 0; i < days.length; i++) ...[
          if (i > 0) Divider(height: 1, color: context.borderColor),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          days[i] == w.today
                              ? S.tr('今天')
                              : _weekday(days[i].date),
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              fontWeight: FontWeight.w600,
                              color: context.textPrimary)),
                      Text('${days[i].date.month}/${days[i].date.day}',
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              color: context.textSecondary)),
                    ],
                  )),
              WeatherGlyph(
                code: days[i].code,
                isDay: days[i] != w.today || w.isDay,
                size: 22,
                color: weatherTint(context, days[i].code,
                    isDay: days[i] != w.today || w.isDay),
              ),
              const SizedBox(width: 10),
              Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(S.tr(WeatherService.describe(days[i].code)),
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: context.textPrimary)),
                      if (days[i].rainChance != null)
                        Text(
                            S.trArgs('降水 {n}%',
                                {'n': days[i].rainChance.toString()}),
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                color: context.isDark
                                    ? context.textSecondary
                                    : AppTheme.info)),
                    ],
                  )),
              Expanded(
                  flex: 4,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                        '${days[i].low?.round() ?? "—"}° / ${days[i].high?.round() ?? "—"}°',
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary)),
                  )),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _weekChart(BuildContext context, WeatherSnapshot w) {
    final days = w.forecast;
    return Padding(
      key: const ValueKey('week-chart'),
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _legendDot(context, context.textPrimary, S.tr('最高')),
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
                    days[i] == w.today ? S.tr('今天') : _weekday(days[i].date)
                ],
                high: context.textPrimary,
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DeerArt(EmptyArtVariant.offline),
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
              onPressed: () => loadWeather(force: true),
              child: Text(S.tr('重试')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _warning(
      BuildContext context, WeatherSnapshot w, Map<String, dynamic> a) {
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['headline'] ?? '气象预警',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('${a['senderName']} · ${a['issuedTime']}'),
              SelectableText([
                a['description'],
                a['instruction'],
                a['criteria'],
                if (a['expireTime'] != null) '有效至 ${a['expireTime']}',
                '和风天气',
                ...?w.bulletins?['credits'] as List?
              ].whereType<String>().join('\n')),
            ])));
  }

  Widget _air(BuildContext context, WeatherSnapshot w, Map<String, dynamic> a) {
    final pm = a['pm25'];
    final at = DateTime.fromMillisecondsSinceEpoch(
            (a['checkedAt'] as num).toInt() * 1000,
            isUtc: true)
        .add(const Duration(hours: 8));
    return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('空气质量　AQI ${a['aqi']} · ${a['category']}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          if (pm is Map) Text('PM₂.₅  ${pm['value']} ${pm['unit']}'),
          Text(
              [
                '中国标准 · 仅供参考 · ${at.toIso8601String().substring(11, 16)} 获取',
                '和风天气',
                ...?(a['credits'] as List?)?.where((s) =>
                    s != WeatherSnapshot.qweatherUrl || !w.credits.contains(s))
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: context.textSecondary)),
        ]));
  }

  Widget _rain(BuildContext context, WeatherSnapshot w) {
    final points = w.upcomingRain;
    final peak =
        points.map((e) => (e['mm'] as num).toDouble()).reduce(math.max);
    String clock(Map<String, dynamic> point) =>
        point['time'].toString().substring(11, 16);
    return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: context.textPrimary.withValues(alpha: .055),
            borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(peak > 0 ? S.tr('未来两小时降水趋势') : S.tr('预报时段内暂无明显降水'),
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: context.textPrimary)),
          const SizedBox(height: 6),
          Text(
              S.trArgs('短时降水 · 每 {step} 分钟 · 峰值 {peak} mm',
                  {'step': w.step.toString(), 'peak': peak.toStringAsFixed(2)}),
              style: TextStyle(fontSize: 12, color: context.textSecondary)),
          if (peak > 0) ...[
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final p in points)
                Expanded(
                    child: Tooltip(
                        message: '${clock(p)}  ${p["mm"]} mm',
                        child: Container(
                            height: 3 + 44 * (p['mm'] as num) / peak,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                                color: p['mm'] == 0
                                    ? context.textTertiary
                                    : context.textPrimary,
                                borderRadius: BorderRadius.circular(4)))))
            ]),
          ],
          const SizedBox(height: 5),
          Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text(clock(points.first)), Text(clock(points.last))]),
        ]));
  }

  Widget _footer(BuildContext context, WeatherSnapshot w) {
    return Column(children: [
      WeatherSource(w, full: true),
      const SizedBox(height: 6),
      Text(
          [
            S.tr('无锡学院附近 · 校区网格数据'),
            S.tr('长按桌面 → 添加小组件 → 掌上锡院 → 校园天气'),
          ].join('\n'),
          textAlign: TextAlign.center,
          style: TextStyle(
              height: 1.5,
              fontSize: AppTheme.fontCaption,
              color: context.textTertiary)),
    ]);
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
    final readings =
        days.expand((day) => [day.low, day.high]).whereType<double>();
    final minT = readings.isEmpty ? 0.0 : readings.reduce(math.min);
    final maxT = readings.isEmpty ? 1.0 : readings.reduce(math.max);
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

    void series(double? Function(WeatherDay) value, Color color) {
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final dots = Paint()..color = color;
      final path = Path();
      var connected = false;
      for (var i = 0; i < days.length; i++) {
        final reading = value(days[i]);
        if (reading == null) {
          connected = false;
          continue;
        }
        final o = Offset(x(i), y(reading));
        if (!connected) {
          connected = true;
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(path, line);
      for (var i = 0; i < days.length; i++) {
        final reading = value(days[i]);
        if (reading != null) {
          canvas.drawCircle(Offset(x(i), y(reading)), 3, dots);
        }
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
