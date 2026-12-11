import 'package:flutter/material.dart';

import '../models/course_model.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'course_background.dart';
import 'course_day_header.dart';
import 'course_grid_widgets.dart';

/// 预览使用与课表页相同的背景、日期栏、课程卡及实际节次。
class CourseStylePreview extends StatelessWidget {
  const CourseStylePreview({
    super.key,
    required this.courses,
    required this.week,
    required this.monday,
    required this.todayWeekday,
    this.blocks = kDefaultCourseBlocks,
    this.singleCourse = false,
  });

  final List<Course> courses;
  final int week;
  final DateTime monday;
  final int todayWeekday;
  final List<CourseBlock> blocks;
  final bool singleCourse;

  static List<Course> _fallback() => const [
        Course(
            id: '_pv1',
            name: '高等数学',
            teacher: '张老师',
            classroom: 'A101',
            weekday: 1,
            startSlot: 1,
            endSlot: 2,
            weeks: '',
            colorValue: 0xFFD2E5F8),
        Course(
            id: '_pv2',
            name: '大学英语',
            teacher: '李老师',
            classroom: '外语楼203',
            weekday: 3,
            startSlot: 1,
            endSlot: 1,
            weeks: '',
            colorValue: 0xFFF8D2D7),
        Course(
            id: '_pv3',
            name: '计算机程序设计实验',
            classroom: '实验实训中心305',
            weekday: 4,
            startSlot: 2,
            endSlot: 3,
            weeks: '',
            colorValue: 0xFFE5D2F8),
        Course(
            id: '_pv4',
            name: '大学物理',
            teacher: '王老师',
            weekday: 1,
            startSlot: 2,
            endSlot: 3,
            weeks: '',
            colorValue: 0xFFD2F0E5),
        // 一门只上前几周的：开「显示非本周课程」时能看到它淡化显示。
        Course(
            id: '_pv5',
            name: '体育',
            classroom: '东操场',
            weekday: 2,
            startSlot: 3,
            endSlot: 3,
            weeks: '1-2周',
            colorValue: 0xFFF8E5D2),
      ];

  static bool _overlaps(Course course, CourseBlock block) =>
      course.startSlot <= block.end && course.endSlot >= block.start;

  @override
  Widget build(BuildContext context) {
    final visible = courses
        .where((course) =>
            (course.isActiveOnWeek(week) ||
                CourseStorage.showOtherWeeksCache) &&
            blocks.any((block) => _overlaps(course, block)))
        .toList();
    final showExample = visible.isEmpty;
    final previewWeek = showExample ? 3 : week;
    final data = showExample ? _fallback() : visible;
    if (singleCourse) {
      final course = data.firstWhere((item) => item.isActiveOnWeek(previewWeek),
          orElse: () => data.first);
      return ClipRRect(
        borderRadius: AppTheme.radiusSmAll,
        child: CourseBackground(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.gapMd),
              child: SizedBox(
                width: 180,
                height: 100,
                child: CourseCardWidget(
                  course: course,
                  dimmed: !course.isActiveOnWeek(previewWeek),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final timeBlocks =
        showExample ? kDefaultCourseBlocks.take(3).toList() : blocks;
    final firstPeriod = timeBlocks
        .where((block) => data.any((course) => _overlaps(course, block)))
        .firstOrNull
        ?.period;
    final previewPeriod = showExample ? 0 : (firstPeriod ?? 0);
    final shownBlocks =
        timeBlocks.where((block) => block.period == previewPeriod).toList();
    final displayed = shownBlocks.isEmpty
        ? <Course>[]
        : [
            for (final course in data)
              if (shownBlocks.any((block) => _overlaps(course, block)))
                course.copyWith(
                  startSlot: course.startSlot
                      .clamp(shownBlocks.first.start, shownBlocks.last.end),
                  endSlot: course.endSlot
                      .clamp(shownBlocks.first.start, shownBlocks.last.end),
                ),
          ];
    final lines = CourseStorage.showGridLinesCache
        ? CourseStorage.gridLineWidthCache
        : 0.0;
    final row = CourseStorage.rowHeightCache;
    final desired = row > 0
        ? row * shownBlocks.length + lines * (shownBlocks.length - 1)
        : 150.0;
    return ClipRRect(
      borderRadius: AppTheme.radiusSmAll,
      child: CourseBackground(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.05,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CourseDayHeader(
                selectedWeek: previewWeek,
                todayWeekday: todayWeekday,
                semesterStart:
                    monday.subtract(Duration(days: (previewWeek - 1) * 7)),
                onSemesterStartChanged: (_) {},
                onWeekChanged: (_) {},
                isDark: context.isDark,
                preview: true,
              ),
              if (shownBlocks.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppTheme.gapLg),
                  child: Text(S.tr('此时段没有课程'),
                      style: TextStyle(color: context.textSecondary)),
                )
              else
                SizedBox(
                  height: desired.clamp(78.0, 156.0),
                  child: SingleChildScrollView(
                    primary: false,
                    physics: desired > 156
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    child: SizedBox(
                      height: desired.clamp(78.0, double.infinity),
                      child: IgnorePointer(
                        child: CourseWeekGrid(
                          blocks: shownBlocks,
                          selectedWeek: previewWeek,
                          todayWeekday: todayWeekday,
                          courses: displayed,
                          isDark: context.isDark,
                          surfaceColor: context.surfaceColor,
                          onOpenAdd: (_, __, ___) {},
                          onOpenDetail: (_) {},
                          onResolveConflict: (_) {},
                          useFixedRowHeight: row >= 12,
                          animateConflicts: false,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
