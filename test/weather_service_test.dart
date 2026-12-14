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

  test('首页与天气页共用一次请求，缓存保留实况、校区和源时间', () async {
    final calls = <Uri>[];
    final time = WeatherService.nowWuxi.toIso8601String().substring(0, 16);
    await http.runWithClient(() async {
      final results =
          await Future.wait([WeatherService.load(), WeatherService.load()]);
      final w = results.first!;
      expect(w.observed, isTrue);
      expect(w.campusForecast, isTrue);
      expect(w.temp, 3.8);
      expect(w.feelsLike, .9);
      expect(w.humidity, 79);
      expect(w.days.single.high, 7);
      expect(w.updateLabel, time.substring(11));
      final cached = (await WeatherService.load())!;
      expect(cached.observed, isTrue);
      expect(cached.checkedAt!.isAtSameMomentAs(w.checkedAt!), isTrue);
      expect(cached.updatedAt, w.updatedAt);
    },
        () => MockClient((request) async {
              calls.add(request.url);
              final data = request.url.host == 'www.nmc.cn'
                  ? observation(time.replaceFirst('T', ' '))
                  : forecast(time);
              return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
            }));
    expect(calls, hasLength(2));
    final model = calls.singleWhere((uri) => uri.host == 'api.open-meteo.com');
    expect(model.queryParameters['latitude'], '31.58517');
    expect(model.queryParameters['longitude'], '120.4656');
  });

  test('实况不可用则保留模型温度，旧预报不能用刚下载的时间冒充新数据', () async {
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
                200))))!;
    expect(w.observed, isFalse);
    expect(w.temp, 5.8);
    expect(w.updatedAt, DateTime.parse('$time+08:00'));
    expect(w.isStale, isTrue);
    expect(WeatherSnapshot.fromJson(w.toJson()).staleForecast, isTrue);
  });
}
