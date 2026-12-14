import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/weather_service.dart';

Map<String, dynamic> observation(String time) => {
      'station': {'city': '无锡', 'province': '江苏省'},
      'publish_time': time,
      'weather': {'temperature': 3.8, 'feelst': 0.9, 'humidity': 79},
      'wind': {'speed': 2.6},
    };

Map<String, dynamic> forecast(String time) => {
      'current': {
        'time': time,
        'temperature_2m': 5.8,
        'apparent_temperature': 0.7,
        'relative_humidity_2m': 71,
        'wind_speed_10m': 21.3,
        'weather_code': 3,
        'is_day': 1,
      },
      'daily': {
        'time': [time.substring(0, 10)],
        'temperature_2m_max': [7]
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WeatherService.latest.value = null;
  });

  test('无锡站时间按东八区处理，拒绝过期、未来、缺测或异地数据', () {
    final now = DateTime.utc(2026, 12, 14, 6, 30);
    final valid = observation('2026-12-14 13:55');
    final reading = WuxiObservation.parse(valid, now)!;
    expect(reading.time, DateTime.utc(2026, 12, 14, 5, 55));
    expect(reading.wind, closeTo(9.36, .01));
    for (final invalid in [
      observation('2026-12-14 12:55'),
      observation('2026-12-14 15:55'),
      observation('unknown'),
      {
        ...valid,
        'station': {'city': '其他', 'province': '江苏省'}
      },
      {
        ...valid,
        'wind': {'speed': 9999}
      },
      {
        ...valid,
        'weather': {'temperature': 9999, 'feelst': 2, 'humidity': 70}
      },
    ]) {
      expect(WuxiObservation.parse(invalid, now), isNull);
    }
  });

  test('首页与天气页共用校区数据并保留来源与短时降水', () async {
    final calls = <Uri>[];
    final time = WeatherService.nowWuxi.toIso8601String().substring(0, 16);
    await http.runWithClient(() async {
      final results =
          await Future.wait([WeatherService.load(), WeatherService.load()]);
      final w = results.first!;
      expect(w.observed, isFalse);
      expect(w.campusForecast, isTrue);
      expect(w.temp, 5.8);
      expect(w.rainTip, contains('带伞'));
      expect((await WeatherService.load())!.source, '和风天气');
      expect((await WeatherService.load())!.upcomingRain.length, 1);
    },
        () => MockClient((request) async {
              calls.add(request.url);
              return http.Response.bytes(
                  utf8.encode(jsonEncode({
                    ...forecast(time),
                    'source': '和风天气',
                    'step': 5,
                    'rainTime': time,
                    'rain': [
                      {'time': time, 'mm': 0.5}
                    ]
                  })),
                  200);
            }));
    expect(calls.single.path, '/api/v2/weather/campus');
  });

  test('共享接口不可用时仍使用校区网格的降水，且不传课表', () async {
    final time = WeatherService.nowWuxi.toIso8601String().substring(0, 16);
    final calls = <Uri>[];
    final result = await http.runWithClient(
        () => WeatherService.load(),
        () => MockClient((request) async {
              calls.add(request.url);
              if (calls.length == 1) return http.Response('', 503);
              return http.Response(
                  jsonEncode({
                    ...forecast(time),
                    'minutely_15': {
                      'time': [time],
                      'precipitation': [0.5]
                    }
                  }),
                  200);
            }));
    expect(calls.first.query, isEmpty);
    expect(calls.last.queryParameters['latitude'], '31.58517');
    expect(calls.last.queryParameters['longitude'], '120.4656');
    expect(result!.step, 15);
    expect(result.sourceLabel, 'Open-Meteo（备用）');
    expect(result.rainTip, contains('带伞'));
  });

  test('共享接口短暂故障先用近期和风数据，跳过备用源', () async {
    final time = WeatherService.nowWuxi.toIso8601String().substring(0, 16);
    final data = WeatherSnapshot.fromOpenMeteo({
      ...forecast(time),
      'source': '和风天气',
      'sourceMode': 'hourly',
      'credits': [WeatherSnapshot.qweatherUrl],
    });
    SharedPreferences.setMockInitialValues(
        {'weather_cache_v4': jsonEncode(data.toJson())});
    final calls = <String>[];
    final result = await http.runWithClient(
        () => WeatherService.load(force: true),
        () => MockClient((r) async {
              calls.add(r.url.host);
              return http.Response('', 503);
            }));
    expect(result!.sourceLabel, '和风天气（逐时估算）');
    expect(result.credits, contains(WeatherSnapshot.qweatherUrl));
    expect(calls, ['con.wxxydouge.icu']);
  });

  test('一小时前的数据不能用刚下载的时间冒充新数据', () async {
    final time = WeatherService.nowWuxi
        .subtract(const Duration(hours: 2))
        .toIso8601String()
        .substring(0, 16);
    final w = (await http.runWithClient(
        () => WeatherService.load(),
        () => MockClient((request) async => request.url.host == 'www.nmc.cn'
            ? http.Response('', 503)
            : http.Response(
                jsonEncode({
                  ...forecast(time),
                  'updatedAt': DateTime.now().toIso8601String()
                }),
                200))));
    expect(w, isNull);
  });

  test('课前窗口使用本地课表，过期降水不会触发提醒', () {
    final now = WeatherService.nowWuxi;
    String fmt(DateTime date) => date.toIso8601String().substring(0, 16);
    final j = {
      ...forecast(fmt(now)),
      'step': 5,
      'rainTime': fmt(now),
      'rain': [
        {'time': fmt(now.add(const Duration(minutes: 15))), 'mm': 0.1}
      ]
    };
    WeatherService.nextClass = DateTime.now().add(const Duration(minutes: 30));
    addTearDown(() => WeatherService.nextClass = null);
    expect(WeatherSnapshot.fromOpenMeteo(j).rainTip, contains('课前'));
    j['rainTime'] = fmt(now.subtract(const Duration(minutes: 20)));
    expect(WeatherSnapshot.fromOpenMeteo(j).rainTip, isNull);
  });
}
