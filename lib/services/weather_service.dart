import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/control_config.dart';
import 'control_service.dart';

/// 无锡市区附近坐标（天气尺度上，校区与市中心没有差别）。
const double _kLat = 31.49;
const double _kLon = 120.31;

/// 一个小时的预报（Open-Meteo 的 hourly 数组里的一列）。
class WeatherHour {
  const WeatherHour({
    required this.time,
    required this.temp,
    required this.code,
    this.rainChance,
  });

  final DateTime time;
  final double temp;
  final int code;
  final int? rainChance;

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'temp': temp,
        'code': code,
        'rainChance': rainChance,
      };

  factory WeatherHour.fromJson(Map<String, dynamic> j) => WeatherHour(
        time: DateTime.parse(j['time'] as String),
        temp: (j['temp'] as num).toDouble(),
        code: (j['code'] as num).toInt(),
        rainChance: (j['rainChance'] as num?)?.toInt(),
      );
}

/// 一天的预报（Open-Meteo 的 daily 数组里的一列）。
class WeatherDay {
  const WeatherDay({
    required this.date,
    required this.code,
    required this.high,
    required this.low,
    this.rainChance,
  });

  final DateTime date;
  final int code;
  final double high;
  final double low;
  final int? rainChance;

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'code': code,
        'high': high,
        'low': low,
        'rainChance': rainChance,
      };

  factory WeatherDay.fromJson(Map<String, dynamic> j) => WeatherDay(
        date: DateTime.parse(j['date'] as String),
        code: (j['code'] as num).toInt(),
        high: (j['high'] as num).toDouble(),
        low: (j['low'] as num).toDouble(),
        rainChance: (j['rainChance'] as num?)?.toInt(),
      );
}

/// 当前天气 + 未来 7 天。
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.temp,
    required this.feelsLike,
    required this.humidity,
    required this.wind,
    required this.code,
    required this.isDay,
    required this.updatedAt,
    required this.days,
    this.hours = const [],
  });

  final double temp;
  final double feelsLike;
  final int humidity;
  final double wind;
  final int code;
  final bool isDay;
  final DateTime updatedAt;
  final List<WeatherDay> days;
  final List<WeatherHour> hours;

  WeatherDay? get today => days.isEmpty ? null : days.first;

  /// 缓存是否已经过期（页面用它在离线旧数据上加一行说明）。
  bool get isStale =>
      DateTime.now().difference(updatedAt) > WeatherService.cacheTtl;

  /// 更新时间换算到无锡当地时间再展示。
  ///
  /// [updatedAt] 是一个瞬间：服务端给的是带 +08:00 的时间，直连时是设备本地时间。
  /// 直接取 `.hour` 在非东八区的手机会显示成用户的时区，而不是天气所在的时区。
  DateTime get updatedWuxi =>
      updatedAt.toUtc().add(const Duration(hours: 8));

  Map<String, dynamic> toJson() => {
        'temp': temp,
        'feelsLike': feelsLike,
        'humidity': humidity,
        'wind': wind,
        'code': code,
        'isDay': isDay,
        'updatedAt': updatedAt.toIso8601String(),
        'days': days.map((d) => d.toJson()).toList(),
        'hours': hours.map((h) => h.toJson()).toList(),
      };

  factory WeatherSnapshot.fromJson(Map<String, dynamic> j) => WeatherSnapshot(
        temp: (j['temp'] as num).toDouble(),
        feelsLike: (j['feelsLike'] as num).toDouble(),
        humidity: (j['humidity'] as num).toInt(),
        wind: (j['wind'] as num).toDouble(),
        code: (j['code'] as num).toInt(),
        isDay: j['isDay'] as bool? ?? true,
        updatedAt: DateTime.parse(j['updatedAt'] as String),
        days: (j['days'] as List)
            .map((e) => WeatherDay.fromJson(e as Map<String, dynamic>))
            .toList(),
        hours: (j['hours'] as List?)
                ?.map((e) => WeatherHour.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  factory WeatherSnapshot.fromOpenMeteo(Map<String, dynamic> j) {
    final cur = j['current'] as Map<String, dynamic>;
    final daily = j['daily'] as Map<String, dynamic>;
    final dates = (daily['time'] as List).cast<String>();
    final codes = (daily['weather_code'] as List);
    final highs = (daily['temperature_2m_max'] as List);
    final lows = (daily['temperature_2m_min'] as List);
    final rains = (daily['precipitation_probability_max'] as List?) ?? const [];
    final hourly = j['hourly'] as Map<String, dynamic>?;
    final hours = <WeatherHour>[];
    if (hourly != null) {
      final times = (hourly['time'] as List?)?.cast<String>() ?? const [];
      final temps = (hourly['temperature_2m'] as List?) ?? const [];
      final codesH = (hourly['weather_code'] as List?) ?? const [];
      final rainsH = (hourly['precipitation_probability'] as List?) ?? const [];
      final n = [times.length, temps.length, codesH.length].reduce((a, b) => a < b ? a : b);
      for (int i = 0; i < n; i++) {
        final temp = temps[i] as num?;
        final code = codesH[i] as num?;
        // 缺值的小时宁可不画，也不要显示成 0° 的假数据。
        if (temp == null || code == null) continue;
        hours.add(WeatherHour(
          time: DateTime.parse(times[i]),
          temp: temp.toDouble(),
          code: code.toInt(),
          rainChance: i < rainsH.length ? (rainsH[i] as num?)?.toInt() : null,
        ));
      }
    }
    return WeatherSnapshot(
      temp: (cur['temperature_2m'] as num).toDouble(),
      feelsLike: (cur['apparent_temperature'] as num).toDouble(),
      humidity: (cur['relative_humidity_2m'] as num).toInt(),
      wind: (cur['wind_speed_10m'] as num).toDouble(),
      code: (cur['weather_code'] as num).toInt(),
      isDay: (cur['is_day'] as num).toInt() == 1,
      // 一律优先用数据自己的时间：服务端缓存命中/上游失败时都靠它，
      // 页面才能诚实地标出「离线数据」。直连 Open-Meteo 没有这个字段，才取现在。
      updatedAt: DateTime.tryParse('${j['updatedAt'] ?? ''}') ?? DateTime.now(),
      days: [
        for (int i = 0; i < dates.length; i++)
          WeatherDay(
            date: DateTime.parse(dates[i]),
            code: _intAt(codes, i),
            high: _doubleAt(highs, i),
            low: _doubleAt(lows, i),
            rainChance: i < rains.length ? (rains[i] as num?)?.toInt() : null,
          ),
      ],
      hours: hours,
    );
  }
}

/// 天气预报：客户端直连 Open-Meteo（无需 key），结果落盘缓存。
///
/// 缓存策略：30 分钟内直接用缓存；过期先联网，联网失败再退回旧缓存
/// （页面会标「离线数据」）。这样断网也能看到上一次的天气。
class WeatherService {
  WeatherService._();

  static const String _kCache = 'weather_cache_v1';
  static const Duration cacheTtl = Duration(minutes: 30);

  /// 无锡当地的「现在」。
  ///
  /// Open-Meteo 在 `timezone=Asia/Shanghai` 下返回的是不带偏移的墙上时间，
  /// 解析后小时数与无锡一致；但拿它跟 `DateTime.now()` 比，在非东八区
  /// 设备上会错位。所有「现在」判断都用这个值。
  static DateTime get nowWuxi =>
      DateTime.now().toUtc().add(const Duration(hours: 8));

  /// 同一次加载只发一个请求。
  ///
  /// 首页卡片和「每日消息」里的天气简报会在启动时同时读取天气；没有这个闸门，
  /// 冷缓存下两边会各打一次上游。显式下拉刷新（[force]）不受它限制。
  static Future<WeatherSnapshot?>? _inflight;

  static Future<WeatherSnapshot?> load({bool force = false}) async {
    if (!force && _inflight != null) return _inflight!;
    final future = _load(force: force);
    _inflight = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight, future)) _inflight = null;
    }
  }

  static Future<WeatherSnapshot?> _load({required bool force}) async {
    final p = await SharedPreferences.getInstance();
    WeatherSnapshot? cached;
    final raw = p.getString(_kCache);
    if (raw != null) {
      try {
        cached =
            WeatherSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        // 老版本/损坏的缓存：当作没有。
      }
    }
    if (!force && cached != null && !cached.isStale) return cached;
    try {
      final fresh = await _fetch();
      await p.setString(_kCache, jsonEncode(fresh.toJson()));
      return fresh;
    } catch (_) {
      return cached;
    }
  }

  static Future<WeatherSnapshot> _fetch() async {
    // 首选控制端代理：服务端统一缓存、后续可以换数据源或加 key，
    // 客户端也不必反复直连境外接口。拿不到就回退直连。
    if (ControlConfig.enabled) {
      try {
        final server = await ControlService.fetchWeather();
        if (server != null &&
            server['current'] is Map &&
            server['daily'] is Map) {
          return WeatherSnapshot.fromOpenMeteo(server);
        }
      } catch (_) {
        // 静默回退到直连。
      }
    }
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '$_kLat',
      'longitude': '$_kLon',
      'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,'
          'is_day,weather_code,wind_speed_10m',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'hourly': 'temperature_2m,weather_code,precipitation_probability',
      'forecast_hours': '36',
      'timezone': 'Asia/Shanghai',
      'forecast_days': '7',
    });
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('weather http ${res.statusCode}');
    }
    return WeatherSnapshot.fromOpenMeteo(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// WMO 天气代码 → 中文短描述（UI 层再包 S.tr）。
  static String describe(int code) {
    if (code == 0) return '晴';
    if (code == 1) return '晴间多云';
    if (code == 2) return '多云';
    if (code == 3) return '阴';
    if (code == 45 || code == 48) return '雾';
    if (code >= 51 && code <= 57) return '毛毛雨';
    if (code >= 61 && code <= 67) return '雨';
    if (code >= 71 && code <= 77) return '雪';
    if (code >= 80 && code <= 82) return '阵雨';
    if (code == 85 || code == 86) return '阵雪';
    if (code == 95) return '雷阵雨';
    if (code == 96 || code == 99) return '雷暴冰雹';
    return '未知';
  }
}

/// 数组越界或空值时返回 0：服务端字段缺失时宁可显示 0°，也不要整页抛异常。
int _intAt(List<dynamic> list, int i) =>
    i < list.length && list[i] != null ? (list[i] as num).toInt() : 0;

double _doubleAt(List<dynamic> list, int i) =>
    i < list.length && list[i] != null ? (list[i] as num).toDouble() : 0;
