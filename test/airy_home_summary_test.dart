import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/course_block.dart';
import 'package:xiyuan_pocket/models/course_day_summary.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/home/course_summary_tile.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

void main() {
  final day = DateTime(2026, 9, 7);
  const lecture = Course(
    id: 'sample-course',
    weekday: 1,
    name: '电路原理与实验',
    classroom: '教学楼 A302',
    startSlot: 1,
    endSlot: 2,
    weeks: '1-16周',
    colorValue: 0xffd9e6ff,
  );
  final later = lecture.copyWith(id: 'english', startSlot: 3, endSlot: 4);
  CourseDaySummary at(int hour, int minute,
          {List<Course>? classes,
          DateTime? date,
          int week = 1,
          List<CourseBlock>? blocks}) =>
      CourseDaySummary.forDay(
          day: date ?? day,
          now: DateTime(2026, 9, 7, hour, minute),
          week: week,
          courses: classes ?? [later, lecture],
          blocks: blocks ?? kDefaultCourseBlocks);

  test('首页区分未导入、无课、上课中、课间与已下课，按节次时间排序', () {
    expect(at(0, 0, classes: []).status, CourseDayStatus.empty);
    expect(at(8, 0, week: 0).status, CourseDayStatus.free);
    expect(at(8, 0, week: 18).status, CourseDayStatus.free);
    expect(at(7, 59).course, lecture);
    expect(at(7, 59).status, CourseDayStatus.next);
    expect(at(8, 0).status, CourseDayStatus.inClass);
    expect(at(8, 0).refreshAt, DateTime(2026, 9, 7, 9, 40));
    expect(at(9, 40).course, later);
    expect(at(9, 40).status, CourseDayStatus.next);
    expect(at(11, 50).status, CourseDayStatus.complete);
    expect(at(11, 50).count, 2);
    expect(at(23, 59, date: DateTime(2026, 9, 14), week: 2).status,
        CourseDayStatus.first);
    expect(at(23, 59, date: DateTime(2026, 9, 8)).status, CourseDayStatus.free);
  });

  test('课表调整上课时间后，首页按同一时间显示，冲突与缺时刻不猜教室', () {
    final custom = mergeCourseBlocks([
      {'start': 1, 'end': 1, 'time': '08:20\n09:05'}
    ]);
    expect(at(8, 10, blocks: custom).status, CourseDayStatus.next);
    expect(at(8, 10, blocks: custom).start, custom.first.startOn(day));
    final conflict = at(7, 0, classes: [lecture, later.copyWith(startSlot: 2)]);
    expect(conflict.status, CourseDayStatus.conflict);
    expect(conflict.course, isNull);
    expect(at(8, 0, blocks: []).status, CourseDayStatus.unknownTime);
    final corrupt = mergeCourseBlocks([
      {'start': 'invalid'},
      {'start': 1, 'time': 930},
    ]);
    expect(at(8, 0, blocks: corrupt).status, CourseDayStatus.unknownTime);
    expect(
        at(8, 0, classes: [
          lecture.copyWith(exceptions: [11])
        ]).status,
        CourseDayStatus.free);
  });

  testWidgets('窄屏大字显示教室，长标题可点，课程卡隐藏选项同样适用', (t) async {
    AppTheme.setAiryClassic(true);
    addTearDown(() {
      AppTheme.setAiryClassic(false);
      CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
    });
    final selected =
        at(7, 0, classes: [lecture.copyWith(name: '电气工程及其自动化专业工程电磁场理论与应用实验课')]);
    var tapped = 0;
    Future<void> show() async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
            body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: SizedBox(
                    width: 270,
                    child: CourseSummaryTile(
                        summary: selected, onTap: () => tapped++)))),
      ));
      await t.pumpAndSettle();
    }

    await show();
    expect(find.text('教学楼 A302'), findsOneWidget);
    expect(find.text('08:00–09:40'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('home-course-summary')));
    expect(tapped, 1);
    CourseStorage.applyDisplayToCache(
        {'showClassroomOnCard': false, 'showNameOnCard': false});
    await show();
    expect(find.text('教学楼 A302'), findsNothing);
    expect(find.text(selected.course!.name), findsNothing);
    expect(t.takeException(), isNull);
  });
}
