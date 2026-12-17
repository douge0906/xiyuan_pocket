import 'package:xiyuan_pocket/pages/tools/empty_classroom_page.dart';
import 'package:xiyuan_pocket/pages/course/move_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/course_table_home_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/resource_export.dart';
import 'package:xiyuan_pocket/widgets/feature_tip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(
      {'user_username': 'demo', 'guide_seen_course_import': true}));
  final now = DateTime.now();
  final week =
      CourseStorage.teachingWeek(now, CourseStorage.defaultSemesterStart(now));
  final day = now.weekday;
  final other = day % 7 + 1;
  final course = Course(
      id: 'main',
      name: '数字电子技术',
      weekday: day,
      startSlot: 1,
      endSlot: 2,
      weeks: '$week',
      colorValue: 0xff89adfa);
  Future<void> hit(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> start(WidgetTester t, {bool conflict = false}) async {
    t.view.physicalSize = const Size(345, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await CourseStorage.saveCourses([
      course,
      if (conflict)
        course.copyWith(
            id: 'other', name: '实验课', weekday: other, startSlot: 3, endSlot: 4)
    ]);
    await t.pumpWidget(
        const ProviderScope(child: MaterialApp(home: CourseTableHomePage())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.longPress(find.text(course.name).first);
    await t.pumpAndSettle();
  }

  testWidgets('预览冲突、切周、撤回重选，仅确认后变更一次课程', (t) async {
    await start(t, conflict: true);
    await hit(t, find.text('仅本次调课'));
    await hit(t, find.text('可视化调课'));
    expect(
        (await SharedPreferences.getInstance())
            .getString('course_move_mode_v1'),
        'visual');
    expect(find.byKey(const ValueKey('move-origin')), findsOneWidget);
    await hit(t, find.byKey(ValueKey('move-$other-3')));
    expect(find.byKey(const ValueKey('move-target')), findsOneWidget);
    expect(find.textContaining('时间冲突 · 实验课'), findsOneWidget);
    expect(find.text('仍然调课'), findsOneWidget);
    expect(
        (await CourseStorage.loadCourses()).first.occursOn(day, week), isTrue);
    await hit(t, find.text('重选'));
    await hit(t, find.byTooltip('下一周'));
    expect(find.byKey(const ValueKey('move-target')), findsNothing);
    await hit(t, find.byKey(ValueKey('move-$other-3')));
    expect(find.textContaining('第 3–4 节'), findsOneWidget);
    await hit(t, find.text('确认调课'));
    final rows = await CourseStorage.loadCourses();
    expect(rows, hasLength(3));
    expect(rows.first.occursOn(day, week), isFalse);
    expect(rows.first.isSuspended(day, week), isFalse);
    expect(rows.last.occursOn(other, week + 1), isTrue);
    expect(rows.last.endSlot, 4);
    expect(find.text('停课'), findsNothing);
  });
  testWidgets('仅本次停课留在课表中，点虚影恢复', (t) async {
    await start(t);
    await hit(t, find.text('仅本次停课'));
    await hit(t, find.text('确认修改'));
    final row = (await CourseStorage.loadCourses()).single;
    expect(row.isSuspended(day, week), isTrue);
    expect(row.occursOn(day, week), isFalse);
    await hit(t, find.text('停课'));
    expect(find.text('恢复本次课程'), findsOneWidget);
    await hit(t, find.text('确认修改'));
    expect(
        (await CourseStorage.loadCourses()).single.occursOn(day, week), isTrue);
    expect(find.text('停课'), findsNothing);
  });
  test('考试修改不会增加条目，拒绝旧快照，允许还原，学校调考优先', () async {
    final exam = {
      'name': '物理',
      'id': 'e1',
      'source': 'server',
      'date': '2026-12-30',
      'start_time': '09:00',
      'classroom': '原教室'
    };
    final revision = StorageService.accountRevision.value;
    await ExamStorage.saveExams([exam]);
    final source = (await ExamStorage.loadExams()).single;
    await ExamStorage.editExam(source, {'classroom': '本地'},
        revisionAtOpen: revision);
    await ExamStorage.saveExams([exam]);
    final local = (await ExamStorage.loadExams()).single;
    expect(local['classroom'], '本地');
    expect(ExamStorage.adjusted(local), isTrue);
    await expectLater(
        ExamStorage.editExam(source, {}, revisionAtOpen: revision),
        throwsStateError);
    await expectLater(
        ExamStorage.editExam(local, null, revisionAtOpen: revision + 1),
        throwsStateError);
    final reverted =
        (await ExamStorage.editExam(local, null, revisionAtOpen: revision))
            .single;
    expect(reverted['classroom'], '原教室');
    await ExamStorage.editExam(reverted, {'classroom': '本地'},
        revisionAtOpen: revision);
    await ExamStorage.saveExams([
      {...exam, 'classroom': '新教室'}
    ]);
    expect((await ExamStorage.loadExams()).single['classroom'], '新教室');
  });
  testWidgets('首次悬浮指引，关闭后下次不重复，使用技巧可恢复长按提示', (t) async {
    await StorageService.saveGuideSeen('course_long_press_closed');
    const page =
        MaterialApp(home: Scaffold(body: FeatureTip(FeatureHelp.resources, child: SizedBox.square(dimension: 44))));
    await t.pumpWidget(page);
    await t.pumpAndSettle();
    await hit(t, find.text('知道了'));
    await t.pumpWidget(const MaterialApp(home: UsageTipsPage()));
    await t.pumpAndSettle();
    await hit(t, find.text('课表长按提示'));
    expect(await StorageService.loadGuideSeen('course_long_press_closed'),
        isFalse);
    await t.pumpWidget(page);
    await t.pumpAndSettle();
    expect(find.text('知道了'), findsNothing);
  });
  testWidgets('新下载走公共下载目录，旧文件走另存选择器', (t) async {
    const channel = MethodChannel('wxxy/resource_exports');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'openDownloads' ? true : '已保存到 下载/掌上锡院/资料.pdf';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('file'))));
    final c = t.element(find.text('file'));
    await ResourceExport.save(c, '/demo/资料.pdf');
    await t.pumpAndSettle();
    await hit(t, find.text('查看下载'));
    await ResourceExport.save(t.element(find.text('file')), '/demo/资料.pdf',
        choose: true);
    expect(calls.map((e) => e.method), ['export', 'openDownloads', 'export']);
    expect(calls.first.arguments['choose'], false);
    expect(calls.last.arguments['choose'], true);
  });

  testWidgets('空教室把三个选项收在快速查询内，取消不触发请求', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
        const ProviderScope(child: MaterialApp(home: EmptyClassroomPage())));
    // 空状态插画持续播放，只等待提示卡、弹层的入场和退场。
    Future<void> animate() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
    }

    await animate();
    expect(find.text('连续两节'), findsNothing);
    await t.tap(find.text('知道了'));
    await animate();
    await t.tap(find.text('快速查询'));
    await animate();
    for (final name in ['当前或下节', '连续两节', '连续三节']) {
      expect(find.text(name), findsOneWidget);
    }
    await t.tap(find.byType(CloseButton).last);
    await animate();
    expect(find.text('连续两节'), findsNothing);
  });
  testWidgets('已选调课方式直接生效，设置允许修改', (t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('course_move_mode_v1', 'form');
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('open'))));
    BuildContext context() => t.element(find.text('open'));
    expect(await chooseMoveMode(context()), MoveMode.form);
    final next = chooseMoveMode(context(), settings: true);
    await t.pumpAndSettle();
    await hit(t, find.text('可视化调课'));
    expect(await next, MoveMode.visual);
    expect(await chooseMoveMode(context()), MoveMode.visual);
  });
}
