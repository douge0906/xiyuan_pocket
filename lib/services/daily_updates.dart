import 'dart:convert';

import 'app_locale.dart';

/// 变动明细只随本机成绩快照保存，默认仅在首页显示数量。
class GradeNotice {
  const GradeNotice(this.count, this.at, [this.changes = const []]);
  final List<String> changes;
  String describe(int level) {
    if (level == 0 || changes.isEmpty) return '';
    return changes.take(3).map((v) {
          final entry = jsonDecode(v) as List;
          final score = entry[2].toString().replaceFirst(RegExp(r'\.0$'), '');
          return level == 1 ? '${entry[1]}' : '${entry[1]} $score';
        }).join('、') +
        (changes.length > 3 ? ' 等' : '');
  }

  final int count;
  final DateTime at;

  static GradeNotice? recent(Map? cache, DateTime now) {
    final raw = cache?['grade_notice'];
    if (raw is! Map || raw['count'] is! int || raw['count'] <= 0) return null;
    final at = DateTime.tryParse(raw['at'].toString());
    if (at == null ||
        at.isAfter(now) ||
        now.difference(at) >= const Duration(hours: 48)) {
      return null;
    }
    return GradeNotice(
        raw['count'],
        at,
        raw['rows'] is List
            ? (raw['rows'] as List).whereType<String>().toList()
            : []);
  }

  static Map<String, int> _scores(List terms) {
    final result = <String, int>{};
    for (final term in terms.whereType<Map>()) {
      final courses = term['courses'];
      if (courses is! List) continue;
      for (final row in courses.whereType<Map>()) {
        final name = (row['kcmc'] ?? '').toString().trim();
        final score = (row['cj'] ?? row['bfzcj'] ?? '').toString().trim();
        if (name.isEmpty || const {'', '-', '—', '暂无', '未录入'}.contains(score)) {
          continue;
        }
        final value = num.tryParse(score)?.toDouble();
        final key = jsonEncode([
          term['name'],
          name,
          value != null && value.isFinite ? value : score
        ]);
        result[key] = (result[key] ?? 0) + 1;
      }
    }
    return result;
  }

  static Map withNotice(String? previous, Map next, DateTime now) {
    if (previous == null || next['semesters'] is! List) return next;
    dynamic old;
    try {
      old = jsonDecode(previous);
    } on FormatException {
      return next;
    }
    if (old is! Map || old['semesters'] is! List) return next;
    final baseline = _scores(old['semesters']);
    final changes = <String>[];
    for (final row in _scores(next['semesters']).entries) {
      final delta = row.value - (baseline[row.key] ?? 0);
      if (delta > 0) changes.addAll(List.filled(delta, row.key));
    }
    final notice = changes.isNotEmpty
        ? GradeNotice(changes.length, now, changes)
        : recent(old, now);
    return {
      ...next,
      if (notice != null)
        'grade_notice': {
          'count': notice.count,
          'rows': notice.changes,
          'at': notice.at.toIso8601String()
        },
    };
  }
}

typedef ElectricityPoint = ({DateTime time, double balance, double? kwh});

class ElectricityEstimate {
  const ElectricityEstimate(this.point, this.days);
  final ElectricityPoint point;
  final double? days;
  static const lowThreshold = 10.0;
  bool get low => point.balance <= lowThreshold;

  static ElectricityEstimate? from(
      List<ElectricityPoint> points, DateTime now) {
    if (points.isEmpty) return null;
    final last = points.last;
    if (!last.balance.isFinite ||
        last.time.isAfter(now) ||
        now.difference(last.time) >= const Duration(hours: 48)) {
      return null;
    }
    var first = last;
    var samples = 1;
    for (final p in points.reversed.skip(1)) {
      // 充值、时钟异常或过旧的记录都不能代表这段时间的用量。
      if (!p.time.isBefore(first.time) ||
          !p.balance.isFinite ||
          p.balance < first.balance ||
          last.time.difference(p.time) > const Duration(days: 14)) {
        break;
      }
      first = p;
      samples++;
    }
    final span = last.time.difference(first.time);
    final spent = first.balance - last.balance;
    double? days;
    if (samples >= 3 &&
        span >= const Duration(days: 2) &&
        spent > 0 &&
        last.balance > 0) {
      days = last.balance * span.inMinutes / (spent * 1440);
    }
    return ElectricityEstimate(last, days);
  }

  String get forecast {
    if (point.balance <= 0) return S.tr('余额已用完，请核对最新电费');
    final n = days;
    if (n == null) return S.tr('需至少 3 次记录，跨满 48 小时且有消耗，充值后重新估算');
    if (n < 1) return S.tr('按近期用量估算，剩余不足 1 天');
    if (n > 90) return S.tr('按近期用量估算，剩余超过 90 天');
    return S.trArgs('按近期用量估算，约可用 {n} 天', {'n': n.toStringAsFixed(1)});
  }
}

String updateTime(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  final d = at.toLocal();
  return S.trArgs('{month}月{day}日 {time}', {
    'month': d.month,
    'day': d.day,
    'time': '${two(d.hour)}:${two(d.minute)}',
  });
}
