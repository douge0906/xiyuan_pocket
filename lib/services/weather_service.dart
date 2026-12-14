import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/control_config.dart';
import 'course_storage.dart';
import 'weather_preferences.dart';
import 'widget_sync_service.dart';

/// 无锡学院校区（WGS84）。不读取手机位置。
const double _kLat = 31.58517;
const double _kLon = 120.4656;

/// 两个接口都返回北京时间。明确偏移，避免随手机所在时区偏移。
DateTime? _wuxiTime(Object? raw) {
  if (raw is! String) return null;
  final text = raw.trim();
  if (!RegExp(r'^\d{4}-\d\d-\d\d[ T]\d\d:\d\d(:\d\d)?$').hasMatch(text)) {
    return null;
  }
  return DateTime.tryParse('$text+08:00');
}

/// 中央气象台无锡站。站点标识有可能变化，先验站名与时效再使用整组实况。
class WuxiObservation {
  const WuxiObservation._(
      this.time, this.temp, this.feelsLike, this.humidity, this.wind);

  final DateTime time;
  final double temp;
  final double feelsLike;
  final int humidity;
  final double wind;

  static WuxiObservation? parse(Map<String, dynamic> data, DateTime now) {
    final station = data['station'];
    final weather = data['weather'];
    final wind = data['wind'];
    final time = _wuxiTime(data['publish_time']);
    if (station is! Map ||
        station['city'] != '无锡' ||
        station['province'] != '江苏省' ||
        weather is! Map ||
        wind is! Map ||
        time == null ||
        time.isAfter(now.add(const Duration(minutes: 5))) ||
        now.difference(time) >= WeatherService.maxAge) {
      return null;
    }
    final temp = weather['temperature'];
    final feels = weather['feelst'];
    final humidity = weather['humidity'];
    final speed = wind['speed'];
    // 缺测值可能为 9999，不能当成气温或用于生成天气建议。
    bool valid(Object? n, int min, int max) =>
        n is num && n.isFinite && n >= min && n <= max;
    if (!valid(temp, -60, 60) ||
        !valid(feels, -90, 90) ||
        !valid(humidity, 0, 100) ||
        !valid(speed, 0, 100)) {
      return null;
    }
    return WuxiObservation._(
        time,
        (temp as num).toDouble(),
        (feels as num).toDouble(),
        (humidity as num).round(),
        (speed as num) * 3.6); // m/s → km/h
  }
}

/// 一个小时的预报（Open-Meteo 的 hourly 数组里的一列）。
class WeatherHour {
  const WeatherHour({
    required this.time,
    required this.temp,
    required this.code,
    this.rainChance,
    this.isDay,
  });

  final DateTime time;
  final double temp;
  final int code;
  final int? rainChance;
  final bool? isDay;

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'temp': temp,
        'code': code,
        'rainChance': rainChance,
        'isDay': isDay,
      };

  factory WeatherHour.fromJson(Map<String, dynamic> j) => WeatherHour(
        time: DateTime.parse(j['time'] as String),
        temp: (j['temp'] as num).toDouble(),
        code: (j['code'] as num).toInt(),
        rainChance: (j['rainChance'] as num?)?.toInt(),
        isDay: j['isDay'] as bool?,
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
  final double? high;
  final double? low;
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
        high: (j['high'] as num?)?.toDouble(),
        low: (j['low'] as num?)?.toDouble(),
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
    this.checkedAt,
    this.observed = false,
    this.campusForecast = false,
    this.staleForecast = false,
    this.source = 'Open-Meteo',
    this.sourceMode = '',
    this.credits = const [],
    this.step = 15,
    this.rain = const [],
    this.rainTime,
    this.air,
    this.bulletins,
    required this.days,
    this.hours = const [],
  });

  final double temp;
  final double feelsLike;
  final int humidity;
  final double wind;
  final int code;
  final bool isDay;

  /// 气温对应的时刻，和客户端检查缓存的时刻分开。
  final DateTime updatedAt;
  final DateTime? checkedAt;
  final bool observed;
  final bool campusForecast;
  final bool staleForecast;
  final String source;
  final String sourceMode;
  static const qweatherUrl = 'https://developer.qweather.com/attribution.html';
  String get sourceLabel {
    if (source == 'Open-Meteo') return 'Open-Meteo（备用）';
    if (source == '和风天气' && sourceMode == 'hourly') return '和风天气（逐时估算）';
    return source;
  }

  final List<String> credits;
  final int step;
  final List<Map<String, dynamic>> rain;
  final DateTime? rainTime;
  final Map<String, dynamic>? air;
  final Map<String, dynamic>? bulletins;
  bool recent(Map<String, dynamic>? data, int seconds) {
    final checked = data?['checkedAt'];
    if (checked is! num || isStale) return false;
    final age = DateTime.now().millisecondsSinceEpoch ~/ 1000 - checked;
    return age >= 0 && age < seconds;
  }

  List<Map<String, dynamic>> get alerts {
    if (!recent(bulletins, 240)) return [];
    return (bulletins?['items'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .where((item) {
      final expires = DateTime.tryParse(item['expireTime']?.toString() ?? '');
      return expires == null || expires.isAfter(DateTime.now());
    }).toList();
  }

  String get attribution => [source, ...credits].join(' · ');
  List<Map<String, dynamic>> get upcomingRain {
    final now = DateTime.now();
    if (rainTime == null ||
        isStale ||
        previousDate ||
        rainTime!.isAfter(now.add(const Duration(minutes: 5))) ||
        now.difference(rainTime!).inMinutes >= (step == 5 ? 15 : 30)) {
      return [];
    }
    return rain
        .where((p) {
          final t = _wuxiTime(p['time']);
          return t != null &&
              t.add(Duration(minutes: step)).isAfter(now) &&
              t.isBefore(now.add(const Duration(hours: 2))) &&
              p['mm'] is num;
        })
        .take(120 ~/ step)
        .toList();
  }

  String? get rainTip {
    if (!WeatherPreferences.on('rain')) return null;
    final points = upcomingRain;
    final now = DateTime.now();
    final course =
        WeatherPreferences.on('course') ? WeatherService.nextClass : null;
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final t = _wuxiTime(p['time'])!;
      final mm = p['mm'] as num;
      if (mm <= 0) continue;
      final near = course != null &&
          course.isAfter(now) &&
          t.isBefore(course.add(const Duration(minutes: 5))) &&
          t.add(Duration(minutes: step)).isAfter(course
              .subtract(Duration(minutes: WeatherPreferences.get('lead'))));
      final snow = p['type'] == 'snow';
      final significant = mm >= 0.2 ||
          (i + 1 < points.length &&
              (points[i + 1]['mm'] as num) > 0 &&
              _wuxiTime(points[i + 1]['time'])!.difference(t).inMinutes ==
                  step);
      if (!significant && !near) continue;
      if (near) return snow ? '课前可能下雪，注意路滑' : '课前可能有降水，记得带伞';
      final clock = t.isBefore(now)
          ? '当前时段'
          : '${p['time'].toString().substring(11, 16)} 前后';
      return snow ? '$clock可能下雪' : '$clock可能有降水，记得带伞';
    }
    return null;
  }

  final List<WeatherDay> days;
  final List<WeatherHour> hours;

  static bool sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  WeatherDay? dayAt(DateTime date) =>
      days.where((item) => sameDay(item.date, date)).firstOrNull;

  WeatherDay? get today => dayAt(WeatherService.nowWuxi);

  List<WeatherDay> get forecast {
    final now = WeatherService.nowWuxi;
    final start = DateTime(now.year, now.month, now.day);
    return days.where((item) => !item.date.isBefore(start)).take(7).toList();
  }

  bool get previousDate => !sameDay(updatedWuxi, WeatherService.nowWuxi);
  bool get isStale =>
      previousDate ||
      staleForecast ||
      cacheAge >= WeatherService.cacheTtl ||
      DateTime.now().difference(updatedAt) >= WeatherService.maxAge;

  Duration get cacheAge => DateTime.now().difference(checkedAt ?? updatedAt);
  bool get needsRefresh =>
      isStale ||
      cacheAge.isNegative ||
      (bulletins != null && cacheAge >= const Duration(minutes: 3));

  String get updateLabel {
    final stamp = updatedWuxi;
    String digits(int value) => value.toString().padLeft(2, '0');
    final date = previousDate ? '${stamp.month}/${stamp.day} ' : '';
    return '$date${digits(stamp.hour)}:${digits(stamp.minute)}';
  }

  /// 更新时间换算到无锡当地时间再展示。
  ///
  /// [updatedAt] 表示气象站发布或模型数据对应的时刻。
  /// 直接取 `.hour` 在非东八区的手机会显示成用户的时区，而不是天气所在的时区。
  DateTime get updatedWuxi => updatedAt.toUtc().add(const Duration(hours: 8));

  Map<String, dynamic> toJson() => {
        'temp': temp,
        'feelsLike': feelsLike,
        'humidity': humidity,
        'wind': wind,
        'code': code,
        'isDay': isDay,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'checkedAt': checkedAt?.toUtc().toIso8601String(),
        'observed': observed,
        'campusForecast': campusForecast,
        'source': source,
        'sourceMode': sourceMode,
        'credits': credits,
        'step': step,
        'rain': rain,
        'rainTime': rainTime?.toIso8601String(),
        'air': air,
        'bulletins': bulletins,
        'staleForecast': staleForecast,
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
        checkedAt: DateTime.tryParse('${j['checkedAt']}'),
        observed: j['observed'] == true,
        campusForecast: j['campusForecast'] == true,
        air: j['air'] as Map<String, dynamic>?,
        bulletins: j['bulletins'] as Map<String, dynamic>?,
        source: j['source'] as String? ?? 'Open-Meteo',
        sourceMode: j['sourceMode'] as String? ?? '',
        credits: (j['credits'] as List? ?? []).cast<String>(),
        step: j['step'] == 5 ? 5 : 15,
        rain: (j['rain'] as List? ?? []).cast<Map<String, dynamic>>(),
        rainTime: DateTime.tryParse(j['rainTime'] ?? ''),
        staleForecast: j['staleForecast'] == true,
        days: (j['days'] as List)
            .map((e) => WeatherDay.fromJson(e as Map<String, dynamic>))
            .toList(),
        hours: (j['hours'] as List?)
                ?.map((e) => WeatherHour.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  factory WeatherSnapshot.fromOpenMeteo(Map<String, dynamic> j,
      {WuxiObservation? observation, bool campus = false}) {
    final cur = j['current'] as Map<String, dynamic>;
    final daily = j['daily'] as Map<String, dynamic>;
    final dates = (daily['time'] as List).cast<String>();
    final codes = (daily['weather_code'] as List?) ?? const [];
    final highs = (daily['temperature_2m_max'] as List?) ?? const [];
    final lows = (daily['temperature_2m_min'] as List?) ?? const [];
    final rains = (daily['precipitation_probability_max'] as List?) ?? const [];
    final hourly = j['hourly'] as Map<String, dynamic>?;
    final hours = <WeatherHour>[];
    if (hourly != null) {
      final times = (hourly['time'] as List?)?.cast<String>() ?? const [];
      final temps = (hourly['temperature_2m'] as List?) ?? const [];
      final codesH = (hourly['weather_code'] as List?) ?? const [];
      final rainsH = (hourly['precipitation_probability'] as List?) ?? const [];
      final daylight = hourly['is_day'] as List? ?? const [];
      final n = [times.length, temps.length, codesH.length]
          .reduce((a, b) => a < b ? a : b);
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
          isDay: i < daylight.length && daylight[i] is num
              ? daylight[i] == 1
              : null,
        ));
      }
    }
    final now = DateTime.now();
    if (cur['temperature_2m'] is! num ||
        (cur['temperature_2m'] as num).abs() > 90 ||
        cur['relative_humidity_2m'] is! num ||
        (cur['relative_humidity_2m'] as num) < 0 ||
        (cur['relative_humidity_2m'] as num) > 100) {
      throw const FormatException('校区天气数值异常');
    }
    final modelTime =
        _wuxiTime(cur['time']) ?? DateTime.tryParse('${j['updatedAt'] ?? ''}');
    if (modelTime == null ||
        modelTime.isAfter(now.add(const Duration(minutes: 15)))) {
      throw const FormatException('天气数据时间无效');
    }
    return WeatherSnapshot(
      temp: observation?.temp ?? (cur['temperature_2m'] as num).toDouble(),
      feelsLike: observation?.feelsLike ??
          (cur['apparent_temperature'] as num).toDouble(),
      humidity:
          observation?.humidity ?? (cur['relative_humidity_2m'] as num).toInt(),
      wind: observation?.wind ?? (cur['wind_speed_10m'] as num).toDouble(),
      code: (cur['weather_code'] as num).toInt(),
      isDay: (cur['is_day'] as num).toInt() == 1,
      updatedAt: observation?.time ?? modelTime,
      checkedAt: now,
      observed: observation != null,
      campusForecast: campus,
      air: j['air'] as Map<String, dynamic>?,
      bulletins: j['bulletins'] as Map<String, dynamic>?,
      source: j['source'] as String? ?? 'Open-Meteo',
      sourceMode: j['sourceMode'] as String? ?? '',
      credits: (j['credits'] as List? ?? []).cast<String>(),
      step: j['step'] == 5 ? 5 : 15,
      rain: (j['rain'] as List? ?? []).cast<Map<String, dynamic>>(),
      rainTime: _wuxiTime(j['rainTime']),
      staleForecast: j['stale'] == true ||
          now.difference(modelTime) >= WeatherService.maxAge,
      days: [
        for (int i = 0; i < dates.length; i++)
          WeatherDay(
            date: DateTime.parse(dates[i]),
            code: _at(codes, i)?.toInt() ?? -1,
            high: _at(highs, i)?.toDouble(),
            low: _at(lows, i)?.toDouble(),
            rainChance: i < rains.length ? (rains[i] as num?)?.toInt() : null,
          ),
      ],
      hours: hours,
    );
  }
}

/// 全校共享同一份结果，控制端不可达时直连校区网格。
class WeatherService {
  WeatherService._();

  static const String _kCache = 'weather_cache_v4';
  static final latest = ValueNotifier<WeatherSnapshot?>(null);
  static const Duration cacheTtl = Duration(minutes: 5);
  static const Duration maxAge = Duration(minutes: 60);

  /// 无锡当地的「现在」。
  ///
  /// Open-Meteo 在 `timezone=Asia/Shanghai` 下返回的是不带偏移的墙上时间，
  /// 解析后小时数与无锡一致；但拿它跟 `DateTime.now()` 比，在非东八区
  /// 设备上会错位。所有「现在」判断都用这个值。
  static DateTime get nowWuxi =>
      DateTime.now().toUtc().add(const Duration(hours: 8));

  /// 同一次加载只发一个请求。
  ///
  /// 首页卡片和「每日消息」里的天气简报会在启动时同时读取天气。
  /// 显式刷新跳过磁盘缓存，同一时间也只发一组请求。
  static Future<WeatherSnapshot?>? _inflight;

  static Future<WeatherSnapshot?> load({bool force = false}) async {
    if (_inflight != null) return _inflight!;
    final future = _withSchedule(force);
    _inflight = future;
    try {
      final result = await future;
      if (identical(_inflight, future)) latest.value = result;
      return result;
    } finally {
      if (identical(_inflight, future)) _inflight = null;
    }
  }

  static DateTime? nextClass;
  static Future<WeatherSnapshot?> _withSchedule(bool force) async {
    await WeatherPreferences.load();
    final loading = _load(force: force);
    nextClass = null;
    if (!WeatherPreferences.on('course') || !WeatherPreferences.on('rain')) {
      return loading;
    }
    try {
      final table = await CourseStorage.activeTable();
      final now = nowWuxi;
      final start =
          table.semesterStart ?? await CourseStorage.loadSemesterStart();
      if (start != null && table.courses.isNotEmpty) {
        final week = CourseStorage.scheduledWeek(
            DateTime(now.year, now.month, now.day),
            CourseStorage.mondayOf(start));
        final slots = WidgetSyncService.slotTimesFrom(
            await CourseStorage.loadTimeBlocks());
        for (final c
            in table.courses.where((c) => c.occursOn(now.weekday, week))) {
          final hhmm = WidgetSyncService.timeTextFor(c, slots).split('-').first;
          final at = DateTime.parse(
              '${now.toIso8601String().substring(0, 10)}T$hhmm+08:00');
          if (at.isAfter(DateTime.now()) &&
              (nextClass == null || at.isBefore(nextClass!))) {
            nextClass = at;
          }
        }
      }
    } catch (_) {/* 无课表时仍可独立使用天气。 */}
    return loading;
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
    if (!force && cached != null && !cached.needsRefresh) return cached;
    try {
      final fresh = await _fetch(cached);
      if (DateTime.now().difference(fresh.updatedAt) >= maxAge) {
        throw const FormatException('天气已过期');
      }
      if (cached != null &&
          fresh.isStale &&
          (!cached.isStale || fresh.updatedAt.isBefore(cached.updatedAt))) {
        return cached;
      }
      await p.setString(_kCache, jsonEncode(fresh.toJson()));
      return fresh;
    } catch (_) {
      if (cached == null ||
          DateTime.now().difference(cached.updatedAt) >= maxAge) {
        return null;
      }
      return cached;
    }
  }

  static Future<WeatherSnapshot> _fetch(WeatherSnapshot? cached) async {
    final recentPrimary = cached != null &&
        cached.source == '和风天气' &&
        !cached.staleForecast &&
        !cached.previousDate &&
        !cached.cacheAge.isNegative &&
        cached.cacheAge < const Duration(minutes: 15) &&
        DateTime.now().difference(cached.updatedAt) <
            const Duration(minutes: 30);
    if (ControlConfig.enabled) {
      try {
        final r = await http
            .get(Uri.parse(ControlConfig.baseUrl + ControlConfig.pathWeather))
            .timeout(const Duration(seconds: 4));
        if (r.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          final w = WeatherSnapshot.fromOpenMeteo(data, campus: true);
          if (w.source == '和风天气' && !w.staleForecast && w.today != null) {
            return w;
          }
          if (recentPrimary) return cached;
          if (!w.isStale) return w;
        }
      } catch (_) {/* 独立校区网格兜底 */}
    }
    if (recentPrimary) return cached;
    return WeatherSnapshot.fromOpenMeteo(await _campusForecast(), campus: true);
  }

  static Future<Map<String, dynamic>> _campusForecast() async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '$_kLat',
      'longitude': '$_kLon',
      'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,'
          'is_day,weather_code,wind_speed_10m',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'hourly': 'temperature_2m,weather_code,precipitation_probability,is_day',
      'forecast_hours': '36',
      'minutely_15': 'precipitation',
      'forecast_minutely_15': '10',
      'timezone': 'Asia/Shanghai',
      'forecast_days': '7',
    });
    final res = await http.get(uri).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw Exception('weather http ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final minutes = data['minutely_15'];
    if (minutes is Map &&
        minutes['time'] is List &&
        minutes['precipitation'] is List) {
      final times = minutes['time'] as List;
      final values = minutes['precipitation'] as List;
      data['rainTime'] = data['current']['time'];
      data['rain'] = [
        for (var i = 0; i < times.length && i < values.length; i++)
          if (values[i] is num) {'time': times[i], 'mm': values[i]}
      ];
    }
    return data;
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

num? _at(List<dynamic> values, int index) =>
    index < values.length ? values[index] as num? : null;
