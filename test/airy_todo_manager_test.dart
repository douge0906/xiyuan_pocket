import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/study_links.dart';
import 'package:xiyuan_pocket/pages/todo_manager_page.dart';
import 'package:xiyuan_pocket/pages/todo_details_page.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/widgets/managed_task_card.dart';

void main() {
  final now = DateTime.now();
  final day = DateUtils.dateOnly(now);
  final yesterday = DateUtils.addDaysToDate(day, -1);
  final tomorrow = DateUtils.addDaysToDate(day, 1);
  final repo = TodoRepository.instance;
  final rows = [
    Todo(id: 'a', title: '昨天的练习', date: yesterday, category: '待处理'),
    Todo(
        id: 'b',
        title: '已归档的练习',
        date: yesterday,
        tag: '待处理',
        completed: true,
        completedDay: Todo.dayKeyOf(yesterday)),
    Todo(
        id: 'c',
        title: '实验报告',
        date: day,
        tag: '实验',
        steps: const ['准备', '提交'],
        checked: const [0],
        dueAt: DateTime(day.year, day.month, day.day, 14, 25)),
    Todo(id: 'd', title: '还书', date: tomorrow),
    Todo(id: 'course_1', date: day, title: '课程'),
    Todo(id: 'r', title: '每周练习', date: day, repeatType: 'daily'),
    Todo(id: '${Todo.learningPrefix}1', date: day, title: '平台作业'),
  ];

  void seed(List<Todo> list) {
    SharedPreferences.setMockInitialValues({
      'guide_seen_feature_tasks': true,
      'todo_advance': -1,
      'todo_list': jsonEncode(list.map((e) => e.toJson()).toList())
    });
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    seed(rows);
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });
  Future<void> show(WidgetTester t,
      {bool compact = false, bool dark = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = compact ? const Size(320, 360) : const Size(390, 844);
    t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    if (compact) t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        home: const TodoManagerPage()));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey('task-$name'));
  Future<void> all(WidgetTester t) => tap(t, find.byTooltip(S.tr('全选')));
  Future<void> back(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  testWidgets('同名标签包含已归档项，状态仅选可批量处理的手动单次待办', (t) async {
    await show(t);
    expect(find.byType(ManagedTaskCard), findsNWidgets(3));
    expect(find.byType(CampusDeer), findsOneWidget);
    expect(find.textContaining('14:25'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await all(t);
    expect(find.text('已选 3 项'), findsOneWidget);
    await tap(t, key('label-待处理'));
    expect(find.text('已选 3 项'), findsNothing);
    expect(find.byType(ManagedTaskCard), findsNWidgets(2));
    expect(find.text('已归档的练习'), findsOneWidget);
    await all(t);
    expect(find.text('已选 2 项'), findsOneWidget);
    expect(key('batch-restore'), findsOneWidget);
    expect(key('batch-complete'), findsOneWidget);
    await back(t);
    expect(key('batch-restore'), findsNothing);
    await tap(t, key('status-yesterday'));
    expect(find.byType(ManagedTaskCard), findsOneWidget);
    expect(find.text('昨天的练习'), findsOneWidget);
    await tap(t, key('status-archived'));
    expect(find.text('已归档的练习'), findsOneWidget);
    expect(find.byType(ManagedTaskCard), findsOneWidget);
  });

  testWidgets('批量移到明天保留归档状态，完成和恢复只作用于筛选结果', (t) async {
    await show(t, dark: true);
    await tap(t, key('label-待处理'));
    await all(t);
    await tap(t, key('batch-tomorrow'));
    final after = await repo.getAll();
    expect(after.take(2).every((e) => DateUtils.isSameDay(e.date, tomorrow)),
        isTrue);
    expect(after[1].isDoneOn(tomorrow), isTrue);
    expect(after.first.isDoneOn(tomorrow), isFalse);
    await all(t);
    await tap(t, key('batch-complete'));
    expect((await repo.getAll()).take(2).every((e) => e.isDoneOn(tomorrow)),
        isTrue);
    await all(t);
    await tap(t, key('batch-restore'));
    final restored = await repo.getAll();
    expect(
        restored.take(2).every((e) => !e.completed && e.completedDay == null),
        isTrue);
    expect(restored.skip(2).map((t) => t.toJson()),
        rows.skip(2).map((t) => t.toJson()));
  });

  testWidgets('批量删除有确认，取消保留选中，删除最后一个标签后回到待处理', (t) async {
    await show(t);
    await tap(t, key('label-待处理'));
    await all(t);
    await tap(t, key('batch-delete'));
    expect(find.text('删除选中的 2 项待办？'), findsOneWidget);
    await tap(t, find.byTooltip('关闭'));
    expect(find.text('已选 2 项'), findsOneWidget);
    expect(await repo.getAll(), hasLength(rows.length));
    await tap(t, key('batch-delete'));
    await tap(t, find.widgetWithText(FilledButton, '删除'));
    expect(
        (await repo.getAll()).map((e) => e.id), rows.skip(2).map((e) => e.id));
    expect(key('label-待处理'), findsNothing);
    expect(t.widget<ChoiceChip>(key('status-pending')).selected, isTrue);
    expect(find.text('实验报告'), findsOneWidget);
  });

  testWidgets('确认期间内容发生变化或切换账号都拒绝旧操作', (t) async {
    await show(t);
    await all(t);
    await tap(t, key('batch-delete'));
    await repo.update(rows.first.copyWith(title: '新名称'));
    await tap(t, find.widgetWithText(FilledButton, '删除'));
    expect(find.text('新名称'), findsOneWidget);
    expect(find.textContaining('待办已变化'), findsOneWidget);
    await all(t);
    await tap(t, key('batch-delete'));
    seed([rows.first.copyWith(title: '另一账号')]);
    StorageService.accountRevision.value++;
    await t.pumpAndSettle();
    await tap(t, find.widgetWithText(FilledButton, '删除'));
    expect((await repo.getAll()).single.title, '另一账号');
    expect(find.text('新名称'), findsNothing);
  });

  testWidgets('原经典保留左右滑动、一键推迟与可点操作菜单', (t) async {
    AppTheme.setAiryClassic(false);
    await show(t);
    expect(find.byType(CampusDeer), findsNothing);
    await t.drag(find.byType(Dismissible).first, const Offset(-320, 0));
    await t.pumpAndSettle();
    expect(find.text('推迟到明天'), findsOneWidget);
    await back(t);
    await t.drag(find.byType(Dismissible).first, const Offset(320, 0));
    await t.pumpAndSettle();
    expect((await repo.getAll()).first.completed, isTrue);
    await tap(t, find.byTooltip('推迟到明天').first);
    expect((await repo.getAll())[2].date, tomorrow);
    await tap(t, find.byTooltip('待办操作').first);
    expect(find.text('改期'), findsOneWidget);
    await back(t);
    seed([]);
    todoChanges.value++;
    await t.pumpAndSettle();
    expect(find.text('还没有单次待办'), findsOneWidget);
  });

  testWidgets('详情中删除步骤后勾选序号跟随，直接保存也收下未提交的输入', (t) async {
    await show(t);
    await tap(t, find.text('实验报告'));
    expect(find.byType(TodoDetailsPage), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('details-step-1')));
    await tap(t, find.byTooltip('移除子任务').first);
    await t.enterText(find.byKey(const ValueKey('details-step-input')), '复核图表');
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('details-save')));
    expect(find.byType(TodoDetailsPage), findsNothing);
    final saved = (await repo.getAll())[2];
    expect(saved.steps, ['提交', '复核图表']);
    expect(saved.checked, [0]);
    expect(saved.tag, '实验');
    expect(saved.dueAt, rows[2].dueAt);
  });

  testWidgets('离开前确认放弃，取消继续编辑，账号切换撤下旧详情', (t) async {
    await show(t);
    await tap(t, find.text('实验报告'));
    await tap(t, find.byKey(const ValueKey('details-step-1')));
    await back(t);
    expect(find.text('放弃更改？'), findsOneWidget);
    await tap(t, find.text('取消'));
    expect(find.text('2/2'), findsOneWidget);
    await back(t);
    await tap(t, find.text('放弃更改'));
    expect((await repo.getAll())[2].checked, [0]);
    await tap(t, find.text('实验报告'));
    seed([]);
    StorageService.accountRevision.value++;
    await t.pumpAndSettle();
    expect(find.text('账号已切换，请重新打开待办'), findsOneWidget);
    expect(find.text('实验报告'), findsNothing);
    expect(find.byKey(const ValueKey('details-save')), findsNothing);
  });

  testWidgets('详情保存冲突后留在编辑页，保留输入且不覆盖外部更新', (t) async {
    await show(t);
    await tap(t, find.text('实验报告'));
    await t.enterText(find.byKey(const ValueKey('details-step-input')), '待补图');
    await t.pumpAndSettle();
    await repo.update(rows[2].copyWith(title: '新标题'));
    await tap(t, find.byKey(const ValueKey('details-save')));
    expect(find.text('待补图'), findsOneWidget);
    expect(find.textContaining('待办已变化'), findsOneWidget);
    expect((await repo.getAll())[2].title, '新标题');
  });

  testWidgets('英文大字小窗独立提醒选日、滚轮确认、清除和取消', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    seed([rows[2]]);
    await show(t, compact: true, dark: true);
    await tap(t, find.text('实验报告'));
    final alarm = find.byKey(const ValueKey('details-alarm'));
    await t.scrollUntilVisible(alarm, 120,
        scrollable: find.byType(Scrollable).first);
    await tap(t, alarm);
    await tap(t, find.byTooltip(S.tr('下个月')));
    await tap(t, find.text(S.tr('确定')));
    await tap(t, find.text(S.tr('确定')));
    expect(find.byTooltip(S.tr('清除提醒')), findsOneWidget);
    await tap(t, find.byTooltip(S.tr('清除提醒')));
    await tap(t, alarm);
    await tap(t, find.text(S.tr('取消')));
    expect(find.byTooltip(S.tr('清除提醒')), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final english in [false, true]) {
    testWidgets('三键导航小窗双倍字号下取消、改期和默认提醒 · $english', (t) async {
      if (english) await AppLocale.setLanguage(AppLanguage.en);
      await show(t, compact: true);
      await tap(t, key('label-待处理'));
      await all(t);
      await tap(t, key('batch-delete'));
      expect(find.text(S.trArgs('删除选中的 {n} 项待办？', {'n': 2})), findsOneWidget);
      await tap(t, find.text(S.tr('取消')));
      await tap(t, key('batch-move'));
      await tap(t, find.text(S.tr('今天')));
      await tap(t, find.text(S.tr('确定')));
      expect((await repo.getAll()).first.date, day);
      await tap(t, find.byTooltip(S.tr('默认提醒')));
      final option = key('default-1440');
      await t.scrollUntilVisible(option, 124,
          scrollable: find.byType(Scrollable).last);
      await tap(t, option);
      expect(
          (await SharedPreferences.getInstance()).getInt('todo_advance'), 1440);
      expect(find.byType(TodoManagerPage), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
