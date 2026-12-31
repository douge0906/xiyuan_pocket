import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/todo_calendar_page.dart';
import 'package:xiyuan_pocket/services/study_agenda.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/add_todo_dialog.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';

void main() {
  final start = DateTime(2026, 9, 7);
  final date = DateTime(2026, 12, 31);
  final agenda = StudyAgenda(start: start, courses: const [
    Course(
        id: 'm',
        name: '实验',
        weekday: 4,
        weeks: '1-25',
        startSlot: 3,
        endSlot: 4,
        colorValue: 0xff222222),
    Course(
        id: 'a',
        name: '高数',
        weekday: 4,
        weeks: '1-25',
        startSlot: 1,
        endSlot: 2,
        colorValue: 0xff202020),
  ], todos: [
    Todo(
        id: 'first',
        title: '实验报告',
        date: date,
        dueAt: DateTime(2026, 12, 31, 10, 30)),
    Todo(
        id: 'weekly',
        title: '小组复盘',
        date: DateTime(2026, 12, 3),
        repeatType: 'weekly',
        repeatDays: const [4],
        completedDates: const ['2026-12-31'],
        dueAt: DateTime(2026, 12, 3, 21)),
    Todo(id: 'next', title: '寒假计划', date: DateTime(2027, 1, 31)),
  ]);
  setUp(() {
    SharedPreferences.setMockInitialValues({'todo_advance': -1});
    FlutterSecureStorage.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> show(WidgetTester t,
      {DateTime? day, Future<StudyAgenda> Function()? loader}) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: TodoCalendarPage(
          initialDate: day ?? date, loadAgenda: loader ?? () async => agenda),
    ));
    await t.pumpAndSettle();
  }

  Future<void> touch(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  test('校历与待办日历不把学期之外的日期当作首末周，会按节次列出课程', () {
    expect(agenda.lessonsOn(DateTime(2026, 9, 3)), isEmpty);
    expect(agenda.lessonsOn(DateTime(2027, 3, 4)), isEmpty);
    expect(agenda.lessonsOn(date).map((c) => c.name), ['高数', '实验']);
  });

  testWidgets('跨年、大小月和手动选日同步清单，同月选择不重新读取本机数据', (t) async {
    t.view.physicalSize = const Size(390, 930);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var loads = 0;
    await show(t, loader: () async {
      loads++;
      return agenda;
    });
    expect(find.text('已完成 1/2 · 2 节课'), findsOneWidget);
    expect(find.text('课程：高数 · 实验'), findsOneWidget);
    expect(t.getTopLeft(find.text('实验报告')).dy,
        lessThan(t.getTopLeft(find.text('小组复盘')).dy));
    expect(find.bySemanticsLabel(RegExp('12 月 31 日.*未完成 1 项.*2 节课')),
        findsOneWidget);
    final next = find.byTooltip('下个月');
    await touch(t, next);
    expect(find.text('寒假计划'), findsOneWidget);
    expect(find.text('实验报告'), findsNothing);
    await touch(t, next);
    String selected() =>
        t.widget<Text>(find.byKey(const ValueKey('todo-selected-date'))).data!;
    expect(selected(), startsWith('2 月 28 日'));
    await touch(t, next);
    expect(selected(), startsWith('3 月 31 日'));
    await touch(t, find.byKey(const ValueKey('task-day-2027-03-02')));
    await touch(t, next);
    expect(selected(), startsWith('4 月 2 日'));
    expect(loads, 1);
    await touch(t, find.text('今天'));
    final now = DateTime.now();
    expect(selected(), startsWith('${now.month} 月 ${now.day} 日'));
  });

  testWidgets('换账号后立即撤下旧内容，慢返回不能写回，读取失败可重试', (t) async {
    final slow = Completer<StudyAgenda>();
    var count = 0;
    await show(t, loader: () async {
      count++;
      if (count == 2) return slow.future;
      if (count == 3) return StudyAgenda(start: start, unavailable: ['待办']);
      return agenda;
    });
    expect(find.text('还有 1 项待办'), findsOneWidget);
    StorageService.accountRevision.value++;
    await t.pump();
    expect(find.text('还有 1 项待办'), findsNothing);
    StorageService.accountRevision.value++;
    await t.pumpAndSettle();
    slow.complete(agenda);
    await t.pumpAndSettle();
    expect(find.text('还有 1 项待办'), findsNothing);
    expect(find.text('这一天没有待办'), findsNothing);
    await touch(t, find.textContaining('重新加载'));
    expect(find.text('还有 1 项待办'), findsOneWidget);
  });

  testWidgets('从选中日期创建，取消不写入，保存后刷新原日清单', (t) async {
    final day = DateUtils.dateOnly(DateTime.now().add(const Duration(days: 3)));
    await show(t, day: day, loader: StudyAgenda.loadTasks);
    final add = find.text('添加待办');
    await touch(t, add);
    expect(
        t.widget<AddTodoDialog>(find.byType(AddTodoDialog)).initialDate, day);
    await touch(t, find.byTooltip('关闭'));
    expect(find.byType(AddTodoDialog), findsNothing);
    expect((await TodoRepository.instance.getByDate(day)), isEmpty);
    await touch(t, add);
    await t.enterText(find.byType(TextField).first, '待办测试');
    await touch(t, find.widgetWithText(FilledButton, '保存'));
    expect((await TodoRepository.instance.getByDate(day)).single.title, '待办测试');
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('还有 1 项待办'), findsOneWidget);
  });

  testWidgets('原经典保留日历，英文字号两倍与横屏可以滚到选中日', (t) async {
    AppTheme.setAiryClassic(false);
    await show(t);
    expect(find.byType(CampusDeer), findsNothing);
    await t.pumpWidget(const SizedBox());
    await AppLocale.setLanguage(AppLanguage.en);
    AppTheme.setAiryClassic(true);
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final s in [
      const Size(320, 690),
      const Size(740, 320),
      const Size(320, 360),
      const Size(700, 925)
    ]) {
      t.view.physicalSize = s;
      await show(t);
      expect(find.byType(CampusDeer), findsOneWidget);
      final add = find.text(S.tr('添加待办'));
      await t.scrollUntilVisible(add, 150,
          scrollable: find.byType(Scrollable).first);
      await touch(t, add);
      expect(find.byType(AddTodoDialog), findsOneWidget);
      await touch(t, find.byTooltip(S.tr('关闭')));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
  });
}
