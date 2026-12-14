import 'dart:convert';
import 'package:pointycastle/digests/sha256.dart';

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

  static String _escape(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll(RegExp(r'[\r\n]+'), r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');

  static String _wrap(String line) {
    final out = StringBuffer();
    var bytes = 0;
    for (final rune in line.runes) {
      final char = String.fromCharCode(rune);
      final width = utf8.encode(char).length;
      if (bytes + width > 75) {
        out.write('\r\n ');
        bytes = 1;
      }
      out.write(char);
      bytes += width;
    }
    return out.toString();
  }

  static String _utc(DateTime time) {
    final value = time
        .toUtc()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(RegExp('[-:]'), '');
    return '${value}Z';
  }

  static String _campus(DateTime wall) =>
      _utc(DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute)
          .subtract(const Duration(hours: 8)));

  String calendar(DateTime generated) {
    final lines = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//XiYuan//Exams//ZH',
      'CALSCALE:GREGORIAN'
    ];
    final ids = <String>{};
    for (final exam in timed.values) {
      final start = _campus(exam.startsAt!);
      final end = _campus(exam.endsAt!);
      final id = base64Url
          .encode(SHA256Digest().process(utf8.encode('$start|${exam.name}')))
          .replaceAll('=', '');
      if (!ids.add(id)) continue;
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:$id@exams.xiyuan',
        'DTSTAMP:${_utc(generated)}',
        'DTSTART:$start',
        'DTEND:$end',
        'SUMMARY:考试 · ${_escape(exam.name)}',
        if (exam.classroom.isNotEmpty) 'LOCATION:${_escape(exam.classroom)}',
        for (final ahead in ['P1D', 'PT2H']) ...[
          'BEGIN:VALARM',
          'TRIGGER:-$ahead',
          'ACTION:DISPLAY',
          'DESCRIPTION:考试提醒 · ${_escape(exam.name)}',
          'END:VALARM',
        ],
        'END:VEVENT',
      ]);
    }
    lines.add('END:VCALENDAR');
    return [...lines.map(_wrap), ''].join('\r\n');
  }
}
