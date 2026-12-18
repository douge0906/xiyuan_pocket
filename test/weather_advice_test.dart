import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xiyuan_pocket/services/weather_advice.dart';
import 'package:xiyuan_pocket/services/weather_preferences.dart';
import 'package:xiyuan_pocket/services/weather_service.dart';
import 'package:xiyuan_pocket/widgets/daily_weather_brief.dart';

WeatherSnapshot _snap({
  double temp = 20,
  int code = 0,
  int humidity = 50,
  double wind = 5,
  double high = 22,
  double low = 16,
  int? rain = 10,
  List<WeatherHour> hours = const [],
}) =>
    WeatherSnapshot(
      temp: temp,
      feelsLike: temp,
      humidity: humidity,
      wind: wind,
      code: code,
      isDay: true,
      updatedAt: DateTime.now(),
      days: [
        WeatherDay(
          date: WeatherService.nowWuxi,
          code: code,
          high: high,
          low: low,
          rainChance: rain,
        ),
      ],
      hours: hours,
    );

void main() {
  test('跨日旧缓存按无锡日期取预报，不把缺测低温当零度', () {
    final now = WeatherService.nowWuxi;
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final snapshot = WeatherSnapshot.fromOpenMeteo({
      'current': {
        'temperature_2m': 6,
        'apparent_temperature': 4,
        'relative_humidity_2m': 70,
        'wind_speed_10m': 2,
        'weather_code': 2,
        'is_day': 0
      },
      'updatedAt':
          DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
      'daily': {
        'time': [yesterday.toIso8601String(), today.toIso8601String()],
        'weather_code': [1, 2],
        'temperature_2m_max': [21, 11],
        'temperature_2m_min': [7, null],
      },
    });
    expect(snapshot.isStale, isTrue);
    expect(snapshot.forecast.single.high, 11);
    expect(snapshot.today!.low, isNull);
    expect(snapshot.isDay, isFalse);
    expect(WeatherSnapshot.fromJson(snapshot.toJson()).today!.low, isNull);
  });

  test('降水概率高时提醒带伞', () {
    expect(weatherAdvice(_snap(rain: 60)), contains('出门带伞'));
  });

  test('雨雪天气码即使降水概率低也提醒带伞', () {
    expect(weatherAdvice(_snap(code: 61, rain: 5)), contains('出门带伞'));
  });

  test('日级降水缺失时用未来小时兜底', () {
    final now = WeatherService.nowWuxi;
    final current = DateTime(now.year, now.month, now.day, now.hour);
    final old = WeatherHour(
        time: current.subtract(const Duration(hours: 1)),
        temp: 19,
        code: 3,
        rainChance: 90);
    final far = WeatherHour(
        time: current.add(const Duration(hours: 13)),
        temp: 19,
        code: 3,
        rainChance: 90);
    final upcoming = WeatherHour(
        time: current.add(const Duration(hours: 4)),
        temp: 19,
        code: 3,
        rainChance: 80);
    expect(weatherAdvice(_snap(rain: null, hours: [old, far])),
        isNot(contains('出门带伞')));
    expect(weatherAdvice(_snap(rain: null, hours: [old, upcoming, far])),
        contains('出门带伞'));
  });

  test('低温提醒加衣', () {
    expect(weatherAdvice(_snap(low: 6, high: 12)), contains('早晚偏冷，加件外套'));
  });

  test('高温提醒补水防晒', () {
    expect(weatherAdvice(_snap(low: 24, high: 35)), contains('午间炎热，补水防晒'));
  });

  test('温差大提醒别急着减衣', () {
    expect(weatherAdvice(_snap(low: 15, high: 28)), contains('昼夜温差大，别急着减衣'));
  });

  test('大风提醒步行留意落枝', () {
    expect(weatherAdvice(_snap(wind: 30)), contains('风大，步行留意落枝'));
  });

  test('闷热提醒通风', () {
    expect(weatherAdvice(_snap(humidity: 90, temp: 28)), contains('闷热，注意通风'));
  });

  test('平稳天气给一句兜底建议', () {
    final tips = weatherAdvice(
        _snap(temp: 20, high: 22, low: 16, rain: 0, wind: 5, humidity: 50));
    expect(tips, ['天气平稳，适合出门']);
  });

  test('个性化关闭后不显示建议，也不误报天气平稳', () {
    addTearDown(
        () => WeatherPreferences.values.value = WeatherPreferences.defaults);
    WeatherPreferences.values.value = {'rain': 0, 'clothing': 0, 'wind': 0};
    expect(weatherAdvice(_snap(low: 4, rain: 90, wind: 35)), isEmpty);
  });

  test('最多两条，避免堆叠', () {
    final tips = weatherAdvice(
        _snap(low: 5, high: 36, rain: 80, wind: 30, humidity: 90, temp: 30));
    expect(tips.length, 2);
  });

  testWidgets('每日天气简报展示天气和建议', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DailyWeatherBriefView(
          weather: _snap(rain: 60, low: 10, high: 18),
        ),
      ),
    ));
    expect(find.textContaining('今天'), findsOneWidget);
    expect(find.textContaining('出门带伞'), findsOneWidget);
  });
}
