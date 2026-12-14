import 'package:flutter/material.dart';

import '../pages/weather_page.dart';
import '../services/app_locale.dart';
import '../services/weather_advice.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import 'weather_feed.dart';
import 'weather_visuals.dart';

/// 「每日消息」顶部的天气简报：当天天气 + 一句建议，点一下进完整天气页。
///
/// 数据走 [WeatherService] 的同一份缓存与单飞请求，不会额外打上游。
class DailyWeatherBrief extends StatefulWidget {
  const DailyWeatherBrief({super.key});

  @override
  State<DailyWeatherBrief> createState() => _DailyWeatherBriefState();
}

class _DailyWeatherBriefState extends State<DailyWeatherBrief>
    with WidgetsBindingObserver, WeatherFeed<DailyWeatherBrief> {
  void _open() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const WeatherPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = weather;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: w == null
          ? _placeholder(context)
          : DailyWeatherBriefView(weather: w, onTap: _open),
    );
  }

  Widget _placeholder(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radiusLg);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: Ink(
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: radius,
          border: Border.all(color: context.borderColor),
        ),
        child: InkWell(
          onTap: weatherLoading ? null : () => loadWeather(force: true),
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: weatherLoading ? _skeleton(context) : _retry(context),
          ),
        ),
      ),
    );
  }

  Widget _skeleton(BuildContext context) => Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.borderColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bar(context, double.infinity, 14),
                const SizedBox(height: 8),
                _bar(context, 150, 11),
              ],
            ),
          ),
        ],
      );

  Widget _retry(BuildContext context) => Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 20, color: context.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              S.tr('天气暂时拿不到，点一下重试'),
              style: TextStyle(
                  fontSize: AppTheme.fontBody, color: context.textSecondary),
            ),
          ),
          Icon(Icons.refresh_rounded, size: 18, color: context.textTertiary),
        ],
      );

  Widget _bar(BuildContext context, double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: context.borderColor,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
      );
}

/// 纯展示部分：给测试和不带加载逻辑的场景用。
class DailyWeatherBriefView extends StatelessWidget {
  const DailyWeatherBriefView({
    super.key,
    required this.weather,
    this.onTap,
  });

  final WeatherSnapshot weather;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tint = weatherTint(context, weather.code, isDay: weather.isDay);
    final today = weather.today;
    final desc = S.tr(WeatherService.describe(weather.code));
    final headline = today == null
        ? '${weather.temp.round()}° · $desc'
        : S.trArgs('今天 {l}–{h}°，{d}', {
            'l': today.low?.round().toString() ?? '—',
            'h': today.high?.round().toString() ?? '—',
            'd': desc,
          });
    final tips = weather.isStale
        ? '${weather.updateLabel} · ${S.tr("离线数据")}'
        : weatherAdvice(weather).map(S.tr).join(' · ');
    final radius = BorderRadius.circular(AppTheme.radiusLg);

    return Semantics(
      button: onTap != null,
      label: '$headline。$tips',
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: Ink(
          decoration: BoxDecoration(
            gradient:
                weatherGradient(context, weather.code, isDay: weather.isDay),
            borderRadius: radius,
            border: Border.all(color: tint.withValues(alpha: .24)),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: .14),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: WeatherGlyph(
                        code: weather.code,
                        isDay: weather.isDay,
                        size: 26,
                        color: tint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '${weather.temp.round()}°',
                              style: TextStyle(
                                fontSize: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                                color: context.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                headline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  color: context.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (tips.isNotEmpty) const SizedBox(height: 4),
                        if (tips.isNotEmpty)
                          Row(
                            children: [
                              Icon(Icons.auto_awesome_rounded,
                                  size: 13, color: tint),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  tips,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppTheme.fontCaption,
                                    color: context.textTertiary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        Text(weather.attribution,
                            style: TextStyle(
                                fontSize: 11, color: context.textTertiary)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: 20, color: context.textTertiary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
