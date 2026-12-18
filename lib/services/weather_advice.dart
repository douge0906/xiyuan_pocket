import 'weather_preferences.dart';
import 'weather_service.dart';

/// 当天最值得说的一两句建议。
///
/// 刻意保持简单、可解释：只看当前天气、今日高低温、降水概率、风速和湿度，
/// 不假装成气象台。返回中文原文，UI 层负责 `S.tr`。
List<String> weatherAdvice(WeatherSnapshot w) {
  final tips = <String>[];
  final today = w.today;
  final tip = w.rainTip;
  final rain = w.upcomingRain.isNotEmpty
      ? null
      : _rainSoon(w) ?? (w.hours.isEmpty ? today?.rainChance : null);
  final rainy = (rain != null && rain >= 40) || _isRainCode(w.code);
  if (tip != null) {
    tips.add(tip);
  } else if (rainy && WeatherPreferences.on('rain')) {
    tips.add('出门带伞');
  }

  if (WeatherPreferences.on('wind') && w.wind >= 25) tips.add('风大，步行留意落枝');
  if (today != null && WeatherPreferences.on('clothing')) {
    final low = today.low;
    final high = today.high;
    if (low != null && low <= 8) {
      tips.add('早晚偏冷，加件外套');
    } else if (low != null && low <= 14) {
      tips.add('早晚偏凉，注意添衣');
    }
    if (high != null && high >= 32) tips.add('午间炎热，补水防晒');
    if (low != null && high != null && high - low >= 10) {
      tips.add('昼夜温差大，别急着减衣');
    }
  }

  if (WeatherPreferences.on('clothing') && w.humidity >= 85 && w.temp >= 24) {
    tips.add('闷热，注意通风');
  }

  if (tips.isEmpty &&
      ['rain', 'clothing', 'wind'].every(WeatherPreferences.on)) {
    tips.add('天气平稳，适合出门');
  }
  return tips.take(2).toList(growable: false);
}

/// 未来 12 小时里最高的降水概率（日级数据缺失时兜底）。
int? _rainSoon(WeatherSnapshot w) {
  final now = WeatherService.nowWuxi;
  final from = DateTime(now.year, now.month, now.day, now.hour);
  final until = DateTime(now.year, now.month, now.day, now.hour + 12);
  final values = w.hours
      .where((h) => !h.time.isBefore(from) && h.time.isBefore(until))
      .map((h) => h.rainChance)
      .whereType<int>()
      .toList();
  if (values.isEmpty) return null;
  return values.reduce((a, b) => a > b ? a : b);
}

bool _isRainCode(int code) =>
    (code >= 51 && code <= 67) || (code >= 80 && code <= 82) || code >= 95;
