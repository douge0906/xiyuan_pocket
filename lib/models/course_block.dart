/// 以默认节次为骨架覆盖用户保存的时刻，并保留额外节次。
List<CourseBlock> mergeCourseBlocks(List<Map<String, dynamic>>? saved) {
  if (saved == null || saved.isEmpty) return kDefaultCourseBlocks;
  final rest = <int, CourseBlock>{};
  for (final j in saved) {
    if (j['start'] is! int || (j['start'] as int) < 1) continue;
    final b = CourseBlock.fromJson(j);
    rest[b.start] = b;
  }
  final merged = <CourseBlock>[];
  for (final def in kDefaultCourseBlocks) {
    final s = rest.remove(def.start);
    if (s == null) {
      merged.add(def);
    } else {
      // label / period / start / end 取骨架的（用户只改时刻，不改结构）
      merged.add(CourseBlock(
        label: def.label,
        period: def.period,
        start: def.start,
        end: def.end,
        time: s.time,
      ));
    }
  }
  // 默认表里没有的节次（用户自己加过的）保留，排在最后
  merged.addAll(rest.values);
  return merged;
}

/// 一个节次块可以覆盖单节或相邻节次。
class CourseBlock {
  final String label;
  final int period; // 0=上午 1=下午 2=晚上
  final int start;
  final int end;
  final String time;

  const CourseBlock({
    required this.label,
    required this.period,
    required this.start,
    required this.end,
    required this.time,
  });

  DateTime? startOn(DateTime day) => _on(day, time.split('\n').first);

  DateTime? endOn(DateTime day) {
    final parts = time.split('\n');
    return parts.length < 2 ? null : _on(day, parts.last);
  }

  static DateTime? _on(DateTime day, String time) {
    final fields = time.trim().split(':');
    if (fields.length != 2) return null;
    final h = int.tryParse(fields.first);
    final m = int.tryParse(fields.last);
    if (h == null || h < 0 || h > 23 || m == null || m < 0 || m > 59) {
      return null;
    }
    return DateTime(day.year, day.month, day.day, h, m);
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'period': period,
        'start': start,
        'end': end,
        'time': time,
      };

  factory CourseBlock.fromJson(Map<String, dynamic> j) => CourseBlock(
        label: j['label'] is String ? j['label'] as String : '',
        period: j['period'] is int ? j['period'] as int : 0,
        start: j['start'] is int ? j['start'] as int : 1,
        end: j['end'] is int ? j['end'] as int : 1,
        time: j['time'] is String ? j['time'] as String : '',
      );
}

/// 默认上课时间块：12 节课，每节课一个单节块。
///
/// ⚠️ 课程表单允许选到第 12 节（`course_form_sheet.dart` 的 List.generate(12)），
///    `course_storage._defaultSlotEnd` 与 `course_reminder_service._defaultSlotStart`
///    也都有第 12 节。这里少一块会让第 12 节的课在网格上 indexWhere 返回 -1 被静默跳过
///    → 课存进去了但课表上看不见（v1.0.9 修正）。
/// period: 0=上午 1=下午 2=晚上
const List<CourseBlock> kDefaultCourseBlocks = [
  CourseBlock(label: '1', period: 0, start: 1, end: 1, time: '08:00\n08:45'),
  CourseBlock(label: '2', period: 0, start: 2, end: 2, time: '08:55\n09:40'),
  CourseBlock(label: '3', period: 0, start: 3, end: 3, time: '10:10\n10:55'),
  CourseBlock(label: '4', period: 0, start: 4, end: 4, time: '11:05\n11:50'),
  CourseBlock(label: '5', period: 1, start: 5, end: 5, time: '13:45\n14:30'),
  CourseBlock(label: '6', period: 1, start: 6, end: 6, time: '14:40\n15:25'),
  CourseBlock(label: '7', period: 1, start: 7, end: 7, time: '15:55\n16:40'),
  CourseBlock(label: '8', period: 1, start: 8, end: 8, time: '16:50\n17:35'),
  CourseBlock(label: '9', period: 2, start: 9, end: 9, time: '18:45\n19:30'),
  CourseBlock(label: '10', period: 2, start: 10, end: 10, time: '19:40\n20:25'),
  CourseBlock(label: '11', period: 2, start: 11, end: 11, time: '20:35\n21:20'),
  CourseBlock(label: '12', period: 2, start: 12, end: 12, time: '21:40\n22:25'),
];
