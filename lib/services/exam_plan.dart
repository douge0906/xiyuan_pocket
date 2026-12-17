import 'dart:convert';

import 'exam_storage.dart';

typedef ExamRow = Map<String, dynamic>;

/// 时间缺失时保留条目，既不猜测考试时长，也不生成错误提醒。
class ExamPlan {
  ExamPlan(List<ExamRow> rows, DateTime now) {
    for (final row in rows) {
      if (ExamStorage.parseDate(row['date']?.toString()) == null) continue;
      final exams = ExamStorage.upcoming([row], now);
      if (exams.isEmpty) {
        finished.add(row);
        continue;
      }
      final item = exams.first;
      final start = item.startsAt;
      final end = item.endsAt;
      if (start == null || end == null) continue;
      for (final other in timed.entries) {
        if (start.isBefore(other.value.endsAt!) &&
            other.value.startsAt!.isBefore(end)) {
          conflicts.addAll([row, other.key]);
        }
      }
      timed[row] = item;
    }
  }

  final finished = <ExamRow>{};
  final conflicts = <ExamRow>{};
  final timed = <ExamRow, ExamCountdown>{};

  /// 同一学期刷新教务安排时标出新增、时间或教室变化。手动项独立保留。
  static Set<ExamRow> changes(List<ExamRow> before, List<ExamRow> after) {
    bool school(ExamRow e) => (e['source'] ?? 'server') == 'server';
    String signature(ExamRow e) => jsonEncode([
          for (final field in [
            'name',
            'date',
            'start_time',
            'end_date',
            'end_time',
            'classroom'
          ])
            e[field]?.toString().trim() ?? '',
        ]);
    final previous = before.where(school).map(signature).toSet();
    if (previous.isEmpty) return {};
    return after
        .where(school)
        .where((e) => !previous.contains(signature(e)))
        .toSet();
  }
}
