import 'course_block.dart';
import 'course_model.dart';

enum CourseDayStatus {
  empty,
  free,
  complete,
  inClass,
  next,
  first,
  conflict,
  unknownTime
}

/// 首页按所选日期汇总当前课表。开学日期、例外周与自定义节次均沿用课表数据。
class CourseDaySummary {
  const CourseDaySummary(this.day, this.count, this.status,
      {this.course, this.start, this.end, this.refreshAt});

  final DateTime day;
  final int count;
  final CourseDayStatus status;
  final Course? course;
  final DateTime? start;
  final DateTime? end;
  final DateTime? refreshAt;

  static CourseDaySummary forDay({
    required DateTime day,
    required DateTime now,
    required int week,
    required List<Course> courses,
    required List<CourseBlock> blocks,
  }) {
    if (courses.isEmpty) return CourseDaySummary(day, 0, CourseDayStatus.empty);
    final active = courses
        .where((c) => week > 0 && c.occursOn(day.weekday, week))
        .toList();
    if (active.isEmpty) return CourseDaySummary(day, 0, CourseDayStatus.free);

    final today =
        day.year == now.year && day.month == now.month && day.day == now.day;
    final slots = <({Course course, DateTime start, DateTime end})>[];
    for (final course in active) {
      bool contains(CourseBlock b, int slot) =>
          b.start <= slot && slot <= b.end;
      final from = blocks
          .where((b) => contains(b, course.startSlot))
          .firstOrNull
          ?.startOn(day);
      final to = blocks
          .where((b) => contains(b, course.endSlot))
          .lastOrNull
          ?.endOn(day);
      if (from == null || to == null || !from.isBefore(to)) {
        return CourseDaySummary(
            day, active.length, CourseDayStatus.unknownTime);
      }
      if (!today || to.isAfter(now)) {
        slots.add((course: course, start: from, end: to));
      }
    }
    if (slots.isEmpty) {
      return CourseDaySummary(day, active.length, CourseDayStatus.complete);
    }
    slots.sort((a, b) => a.start.compareTo(b.start));
    final first = slots.first;
    final ongoing = today && !first.start.isAfter(now);
    final overlaps = slots.skip(1).where((s) => s.start.isBefore(first.end));
    if (overlaps.isNotEmpty) {
      var next = first.end;
      for (final slot in overlaps) {
        if (slot.end.isBefore(next)) next = slot.end;
      }
      return CourseDaySummary(day, active.length, CourseDayStatus.conflict,
          start: first.start, end: first.end, refreshAt: today ? next : null);
    }
    return CourseDaySummary(
        day,
        active.length,
        !today
            ? CourseDayStatus.first
            : ongoing
                ? CourseDayStatus.inClass
                : CourseDayStatus.next,
        course: first.course,
        start: first.start,
        end: first.end,
        refreshAt: today ? (ongoing ? first.end : first.start) : null);
  }
}
