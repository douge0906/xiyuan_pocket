import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/course_table_home_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';

void main() {
  testWidgets('考试同步到已有课程的课表后两张卡都可查看', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final today = DateTime.now();
    final week = CourseStorage.teachingWeek(
        today, CourseStorage.defaultSemesterStart(today));
    await CourseStorage.saveCourses([
      Course(
        id: 'regular-class',
        name: '原有课程',
        weekday: today.weekday,
        startSlot: 1,
        endSlot: 3,
        weeks: '$week',
        colorValue: 0xFFE1E9FF,
      ),
    ]);
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: CourseTableHomePage()),
    ));
    await tester.pump();
    expect(find.text('原有课程'), findsOneWidget);

    await ExamStorage.addManualExam({
      'name': '概率统计',
      'start_time': '09:00',
      'end_time': '11:00',
      'date': today.toIso8601String().split('T').first,
    });
    await tester.pump();
    final cell = find.byType(ConflictCell);
    final examCard =
        find.descendant(of: cell, matching: find.text('考试 · 概率统计'));
    expect(cell, findsOneWidget);
    expect(examCard, findsOneWidget);
    expect(tester.widget<ConflictCell>(cell).onResolve, isNull);

    await tester.tap(examCard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('概率统计'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(
        find.descendant(of: cell, matching: find.text('原有课程')), findsOneWidget);
    expect((await CourseStorage.loadCourses()).single.id, 'regular-class');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
