import 'package:flutter/material.dart';

import '../pages/weather_page.dart';
import '../services/app_locale.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import 'weather_feed.dart';
import 'app_card.dart';
import 'weather_visuals.dart';

/// 首页天气简报卡：当前温度 + 今日高低温，点一下进完整天气页。
///
/// 数据优先读本地缓存（见 [WeatherService]），所以断网时也能显示上次结果。
/// 视觉和天气页同源：一层很淡的天气色、一个大号温度、其余全部留白。
class HomeWeatherCard extends StatefulWidget {
  const HomeWeatherCard({super.key});

  @override
  State<HomeWeatherCard> createState() => _HomeWeatherCardState();
}

class _HomeWeatherCardState extends State<HomeWeatherCard>
    with WidgetsBindingObserver, WeatherFeed<HomeWeatherCard> {
  void _openPage() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const WeatherPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final tint = weatherTint(context, w?.code ?? 3, isDay: w?.isDay ?? true);
    final isDark = context.isDark;
    if (!context.designStyle.isClassic) {
      return AppCard(
        radius: AppTheme.radiusLg,
        patchIndex: 3,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: InkWell(
          onTap: _openPage,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: weatherLoading && w == null
                ? _skeleton(context)
                : _content(context, w),
          ),
        ),
      );
    }
    final radius = BorderRadius.circular(AppTheme.radiusLg);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Container(
        decoration: BoxDecoration(
          boxShadow: AppTheme.cardShadowFor(isDark),
          borderRadius: radius,
        ),
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: context.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(
                    tint.withValues(alpha: isDark ? .26 : .16),
                    context.surfaceColor,
                  ),
                  context.surfaceColor,
                ],
                stops: const [0, .88],
              ),
            ),
            child: InkWell(
              onTap: _openPage,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: weatherLoading && w == null
                    ? _skeleton(context)
                    : _content(context, w),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _skeleton(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: context.borderColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
        );
    return Row(children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: context.borderColor,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(84, 14),
          const SizedBox(height: 6),
          bar(132, 11),
        ],
      ),
    ]);
  }

  Widget _content(BuildContext context, WeatherSnapshot? w) {
    if (w == null) {
      return Row(children: [
        Icon(Icons.cloud_off_rounded, size: 22, color: context.textTertiary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            S.tr('天气暂时拿不到，点一下重试'),
            style: TextStyle(
                fontSize: AppTheme.fontBody, color: context.textSecondary),
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: context.textTertiary),
      ]);
    }
    final today = w.today;
    final tint = weatherTint(context, w.code, isDay: w.isDay);
    final rain = today?.rainChance;
    final detail = today == null
        ? S.tr('今天没有预报数据')
        : S.trArgs('最低 {l}° · 最高 {h}°', {
              'l': today.low?.round().toString() ?? '—',
              'h': today.high?.round().toString() ?? '—',
            }) +
            (rain == null ? '' : ' · ${S.trArgs('降水 {n}%', {'n': '$rain'})}');

    return Row(
      children: [
        WeatherGlyph(
          code: w.code,
          isDay: w.isDay,
          size: 42,
          color: tint,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.location_on_rounded,
                      size: 13, color: context.textTertiary),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      '${S.tr(w.observed ? "无锡站实况" : "无锡学院附近")} · ${w.updateLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textTertiary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${w.temp.round()}°',
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w200,
                      height: .95,
                      letterSpacing: -1.2,
                      color: context.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      S.tr(WeatherService.describe(w.code)),
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          color: context.textSecondary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                w.isStale ? '${S.tr("离线数据")} · $detail' : w.rainTip ?? detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    color: context.textTertiary),
              ),
              Text(w.attribution,
                  style: TextStyle(fontSize: 11, color: context.textTertiary)),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: context.textTertiary),
      ],
    );
  }
}
