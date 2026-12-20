part of 'course_grid_widgets.dart';

typedef _PlacedCourse = ({Course course, int startIdx, int endIdx, bool active});

/// 按周次与课程/节次快照缓存网格分组与停课索引，避免每次 build 重扫全表。
class _WeekGridPlan {
  final Map<int, List<_PlacedCourse>> byWeekday;
  final Map<int, List<List<_PlacedCourse>>> groupsByWeekday;
  final Map<int, List<Course>> suspended;

  const _WeekGridPlan({
    required this.byWeekday,
    required this.groupsByWeekday,
    required this.suspended,
  });

  static const int _maxEntries = 24;
  static final Map<_WeekGridPlanKey, _WeekGridPlan> _cache = {};

  static _WeekGridPlan resolve({
    required List<Course> courses,
    required List<CourseBlock> blocks,
    required int selectedWeek,
    required int todayWeekday,
    required bool activeOnly,
    required Set<String> examIds,
    required bool trackSuspended,
  }) {
    final key = _WeekGridPlanKey(
      courses: courses,
      coursesLen: courses.length,
      blocks: blocks,
      blocksLen: blocks.length,
      selectedWeek: selectedWeek,
      todayWeekday: todayWeekday,
      activeOnly: activeOnly,
      examIdsLen: examIds.length,
      examIdsHash: Object.hashAllUnordered(examIds),
      trackSuspended: trackSuspended,
      weekCount: CourseStorage.weekCountCache,
      showOtherWeeks: CourseStorage.showOtherWeeksCache,
      todayLast: CourseStorage.todayLastCache,
    );
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final plan = _compute(
      courses: courses,
      blocks: blocks,
      selectedWeek: selectedWeek,
      todayWeekday: todayWeekday,
      activeOnly: activeOnly,
      examIds: examIds,
      trackSuspended: trackSuspended,
    );
    if (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = plan;
    return plan;
  }

  static _WeekGridPlan _compute({
    required List<Course> courses,
    required List<CourseBlock> blocks,
    required int selectedWeek,
    required int todayWeekday,
    required bool activeOnly,
    required Set<String> examIds,
    required bool trackSuspended,
  }) {
    final suspended = <int, List<Course>>{};
    final byWeekday = <int, List<_PlacedCourse>>{};
    for (final course in courses) {
      final startIdx = _indexForSlot(blocks, course.startSlot, isEnd: false);
      final endIdx = _indexForSlot(blocks, course.endSlot, isEnd: true);
      if (startIdx == -1 || endIdx == -1 || endIdx < startIdx) {
        assert(() {
          debugPrint('[course-grid] 丢弃越界课程 ${course.id} '
              '${course.name} slot=${course.startSlot}-${course.endSlot}');
          return true;
        }());
        continue;
      }
      for (var wd = 1; wd <= 7; wd++) {
        final week =
            CourseStorage.weekOfColumn(selectedWeek, wd, todayWeekday);
        if (selectedWeek > CourseStorage.weekCountCache &&
            week == selectedWeek) {
          continue;
        }
        if (course.exceptions.contains(week * 10 + wd)) {
          if (trackSuspended && week >= 1 && course.isSuspended(wd, week)) {
            suspended.putIfAbsent(wd, () => []).add(course);
          }
          continue;
        }
        final active = course.occursOn(wd, week);
        if (!active) {
          if (activeOnly ||
              !CourseStorage.showOtherWeeksCache ||
              examIds.contains(course.id)) {
            continue;
          }
          final matches = switch (course.pattern) {
            CoursePattern.fixed => course.weekday == wd,
            CoursePattern.daily => true,
            CoursePattern.workday => wd <= 5,
          };
          if (!matches) continue;
        }
        byWeekday.putIfAbsent(wd, () => []).add((
          course: course,
          startIdx: startIdx,
          endIdx: endIdx,
          active: active,
        ));
      }
    }

    final groupsByWeekday = <int, List<List<_PlacedCourse>>>{};
    for (final entry in byWeekday.entries) {
      final items = entry.value..sort((a, b) => a.startIdx - b.startIdx);
      final groups = <List<_PlacedCourse>>[];
      for (final it in items) {
        if (groups.isNotEmpty) {
          var maxEnd = -1;
          for (final e in groups.last) {
            if (e.endIdx > maxEnd) maxEnd = e.endIdx;
          }
          if (it.startIdx <= maxEnd) {
            groups.last.add(it);
            continue;
          }
        }
        groups.add([it]);
      }
      groupsByWeekday[entry.key] = groups;
    }
    return _WeekGridPlan(
      byWeekday: byWeekday,
      groupsByWeekday: groupsByWeekday,
      suspended: suspended,
    );
  }
}

class _WeekGridPlanKey {
  final List<Course> courses;
  final int coursesLen;
  final List<CourseBlock> blocks;
  final int blocksLen;
  final int selectedWeek;
  final int todayWeekday;
  final bool activeOnly;
  final int examIdsLen;
  final int examIdsHash;
  final bool trackSuspended;
  final int weekCount;
  final bool showOtherWeeks;
  final bool todayLast;

  const _WeekGridPlanKey({
    required this.courses,
    required this.coursesLen,
    required this.blocks,
    required this.blocksLen,
    required this.selectedWeek,
    required this.todayWeekday,
    required this.activeOnly,
    required this.examIdsLen,
    required this.examIdsHash,
    required this.trackSuspended,
    required this.weekCount,
    required this.showOtherWeeks,
    required this.todayLast,
  });

  @override
  bool operator ==(Object other) =>
      other is _WeekGridPlanKey &&
      identical(courses, other.courses) &&
      coursesLen == other.coursesLen &&
      identical(blocks, other.blocks) &&
      blocksLen == other.blocksLen &&
      selectedWeek == other.selectedWeek &&
      todayWeekday == other.todayWeekday &&
      activeOnly == other.activeOnly &&
      examIdsLen == other.examIdsLen &&
      examIdsHash == other.examIdsHash &&
      trackSuspended == other.trackSuspended &&
      weekCount == other.weekCount &&
      showOtherWeeks == other.showOtherWeeks &&
      todayLast == other.todayLast;

  @override
  int get hashCode => Object.hash(
        identityHashCode(courses),
        coursesLen,
        identityHashCode(blocks),
        blocksLen,
        selectedWeek,
        todayWeekday,
        activeOnly,
        examIdsLen,
        examIdsHash,
        trackSuspended,
        weekCount,
        showOtherWeeks,
        todayLast,
      );
}

class _VerticalGridLinesPainter extends CustomPainter {
  final double timeColWidth;
  final double dayWidth;
  final double lineWidth;
  final Color color;

  const _VerticalGridLinesPainter({
    required this.timeColWidth,
    required this.dayWidth,
    required this.lineWidth,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = lineWidth;
    for (int c = 0; c < 7; c++) {
      final x = timeColWidth + c * dayWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalGridLinesPainter oldDelegate) =>
      oldDelegate.timeColWidth != timeColWidth ||
      oldDelegate.dayWidth != dayWidth ||
      oldDelegate.lineWidth != lineWidth ||
      oldDelegate.color != color;
}

/// 缓存课表卡行预算结果，避免周次滑动与重建时每卡重复跑 3 次 TextPainter.layout。
class _CardLinePlan {
  final int nameLines;
  final int teacherLines;
  final int classroomLines;

  const _CardLinePlan(this.nameLines, this.teacherLines, this.classroomLines);

  static const int _maxEntries = 256;
  static final Map<_CardLineKey, _CardLinePlan> _cache = {};

  static _CardLinePlan resolve({
    required List<String> rendered,
    required Map<String, String> labels,
    required Map<String, TextStyle> styles,
    required DefaultTextStyle inherited,
    required TextDirection direction,
    required double maxWidth,
    required double availHeight,
    required double gap,
    required double scale,
    required bool chalk,
    required int cardMaxLines,
    required bool classroomFirst,
  }) {
    final key = _CardLineKey(
      name: rendered.contains('name') ? (labels['name'] ?? '') : '',
      classroom:
          rendered.contains('classroom') ? (labels['classroom'] ?? '') : '',
      teacher: rendered.contains('teacher') ? (labels['teacher'] ?? '') : '',
      order: rendered.join(','),
      maxWidthHalfPx: (maxWidth * 2).round(),
      availHeightHalfPx: (availHeight * 2).round(),
      scaleMillis: (scale * 1000).round(),
      chalk: chalk,
      cardMaxLines: cardMaxLines,
      classroomFirst: classroomFirst,
      fontFamily: inherited.style.fontFamily ?? '',
      direction: direction,
    );
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }

    final lineHeights = <String, List<double>>{};
    for (final k in rendered) {
      final painter = TextPainter(
        text: TextSpan(
            text: labels[k], style: inherited.style.merge(styles[k])),
        maxLines: k == 'name'
            ? cardMaxLines
            : k == 'teacher'
                ? 1
                : null,
        textDirection: direction,
        textHeightBehavior: inherited.textHeightBehavior,
      )..layout(maxWidth: maxWidth);
      lineHeights[k] =
          painter.computeLineMetrics().map((line) => line.height).toList();
      painter.dispose();
    }
    var nameLines = lineHeights['name']?.length ?? 0;
    var teacherLines = lineHeights['teacher']?.length ?? 0;
    var classroomLines = lineHeights['classroom']?.length ?? 0;

    double usedHeight() {
      var total = 0.0;
      var first = true;
      for (final k in rendered) {
        final lines = switch (k) {
          'name' => nameLines,
          'classroom' => classroomLines,
          _ => teacherLines,
        };
        if (lines <= 0) continue;
        if (!first) total += gap;
        total += lineHeights[k]!.take(lines).fold<double>(0, (a, b) => a + b);
        first = false;
      }
      return total;
    }

    while (usedHeight() > availHeight) {
      if (teacherLines > 0) {
        teacherLines = 0;
      } else if (classroomFirst && nameLines > 0 && classroomLines > 0) {
        nameLines--;
      } else if (!classroomFirst && classroomLines > 0 && nameLines > 0) {
        classroomLines--;
      } else if (nameLines > 0) {
        nameLines--;
      } else if (classroomLines > 0) {
        classroomLines--;
      } else {
        break;
      }
    }

    final plan = _CardLinePlan(nameLines, teacherLines, classroomLines);
    if (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = plan;
    return plan;
  }
}

class _CardLineKey {
  final String name;
  final String classroom;
  final String teacher;
  final String order;
  final int maxWidthHalfPx;
  final int availHeightHalfPx;
  final int scaleMillis;
  final bool chalk;
  final int cardMaxLines;
  final bool classroomFirst;
  final String fontFamily;
  final TextDirection direction;

  const _CardLineKey({
    required this.name,
    required this.classroom,
    required this.teacher,
    required this.order,
    required this.maxWidthHalfPx,
    required this.availHeightHalfPx,
    required this.scaleMillis,
    required this.chalk,
    required this.cardMaxLines,
    required this.classroomFirst,
    required this.fontFamily,
    required this.direction,
  });

  @override
  bool operator ==(Object other) =>
      other is _CardLineKey &&
      name == other.name &&
      classroom == other.classroom &&
      teacher == other.teacher &&
      order == other.order &&
      maxWidthHalfPx == other.maxWidthHalfPx &&
      availHeightHalfPx == other.availHeightHalfPx &&
      scaleMillis == other.scaleMillis &&
      chalk == other.chalk &&
      cardMaxLines == other.cardMaxLines &&
      classroomFirst == other.classroomFirst &&
      fontFamily == other.fontFamily &&
      direction == other.direction;

  @override
  int get hashCode => Object.hash(
        name,
        classroom,
        teacher,
        order,
        maxWidthHalfPx,
        availHeightHalfPx,
        scaleMillis,
        chalk,
        cardMaxLines,
        classroomFirst,
        fontFamily,
        direction,
      );
}
