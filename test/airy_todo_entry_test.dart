import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/add_todo_dialog.dart';
import 'package:xiyuan_pocket/pages/date_pick_dialog.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'todo_advance': -1});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  test('默认时长和自定义提前量分别显示，不改存储的分钟数', () async {
    expect(todoReminderOptions.map(todoReminderLabel),
        containsAll(['提前 1 小时提醒', '提前 2 小时提醒', '提前 1 天提醒']));
    expect(todoReminderLabel(62), '提前 62 分钟提醒');
    await AppLocale.setLanguage(AppLanguage.en);
    expect(todoReminderLabel(1440), '1 day before');
    expect(todoReminderLabel(30), '30 min before');
  });

  for (final english in [false, true]) {
    testWidgets('小窗双倍字号选日、改期与返回保留内容和时刻 · $english', (t) async {
      if (english) await AppLocale.setLanguage(AppLanguage.en);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 360);
      t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(t.view.resetPadding);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month + 2, 0);
      Todo? saved;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      saved = await AddTodoDialog.show(context,
                          initialDate: day,
                          initialTitle: '实验报告',
                          initialDescription: '带上数据',
                          initialHour: 14,
                          initialMinute: 25);
                    },
                    child: const Text('go')))),
      ));
      await tap(t, find.text('go'));
      expect(find.text(S.tr('不提醒')), findsOneWidget);
      final wheels = find.byType(CupertinoPicker);
      await t.ensureVisible(wheels.first);
      await t.pumpAndSettle();
      t.widget<CupertinoPicker>(wheels.first).scrollController!.jumpToItem(15);
      await t.pumpAndSettle();
      await tap(t, find.text(S.tr('每周')));
      final modify = find.byKey(const ValueKey('task-change-date'));
      await tap(t, modify);
      expect(find.byType(DatePickPanel), findsOneWidget);
      await tap(t, find.byTooltip(S.tr('下个月')));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(DatePickPanel), findsNothing);
      expect(find.text('实验报告'), findsOneWidget);
      expect(find.text('带上数据'), findsOneWidget);
      expect(
          t
              .widget<CupertinoPicker>(wheels.first)
              .scrollController!
              .selectedItem,
          15);
      expect(
          t.widget<CupertinoPicker>(wheels.last).scrollController!.selectedItem,
          25);
      await tap(t, modify);
      await tap(t, find.byTooltip(S.tr('下个月')));
      final target = DateTime(day.year, day.month + 1, 1);
      final chosen =
          find.byKey(ValueKey('pick-day-${target.year}-${target.month}-1'));
      await tap(t, chosen);
      await tap(t, find.text(S.tr('确定')));
      await tap(t, find.text(S.tr('重要')));
      await tap(t, find.widgetWithText(FilledButton, S.tr('保存')));
      expect(t.takeException(), isNull);
      expect(saved!.title, '实验报告');
      expect(saved!.date, target);
      expect(saved!.dueAt, DateTime(target.year, target.month, 1, 15, 25));
      expect(saved!.priority, 1);
      expect(saved!.repeatDays, [target.weekday]);
      expect(saved!.reminderTime, isNull);
    });
  }

  for (final explicit in [false, true]) {
    testWidgets('已选星期或已有打卡不被改期覆盖 · 手选 $explicit', (t) async {
      final now = DateTime.now();
      final original = DateTime(now.year, now.month + 1, 1);
      final next = DateTime(original.year, original.month, 2);
      final extra = (original.weekday + 1) % 7 + 1;
      final old = Todo(
          id: 'weekly',
          date: original,
          title: '周会',
          repeatType: 'weekly',
          repeatDays: [original.weekday],
          completedDates: [Todo.dayKeyOf(original)]);
      Todo? saved;
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: Builder(
                  builder: (ctx) => TextButton(
                      onPressed: () async {
                        saved = await AddTodoDialog.show(ctx,
                            initialDate: original,
                            initialTitle: old.title,
                            editTodo: explicit ? null : old);
                      },
                      child: const Text('go'))))));
      await tap(t, find.text('go'));
      if (explicit) {
        await tap(t, find.text('每周'));
        await tap(
            t, find.text(const ['一', '二', '三', '四', '五', '六', '日'][extra - 1]));
      }
      await tap(t, find.byKey(const ValueKey('task-change-date')));
      await tap(
          t, find.byKey(ValueKey('pick-day-${next.year}-${next.month}-2')));
      await tap(t, find.text('确定'));
      await tap(t, find.widgetWithText(FilledButton, explicit ? '保存' : '保存修改'));
      expect(saved!.date, next);
      expect(saved!.repeatDays,
          unorderedEquals([original.weekday, if (explicit) extra]));
      expect(saved!.completedDates, explicit ? isEmpty : old.completedDates);
    });
  }

  testWidgets('闰年和短月沿用原号数，首尾只能选范围内的日期', (t) async {
    DateTime? selection;
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
          body: Center(
              child: SizedBox(
                  width: 320,
                  height: 300,
                  child: DatePickPanel(
                      initial: DateTime(2028, 1, 31),
                      first: DateTime(2028, 1, 30),
                      last: DateTime(2028, 3, 12),
                      onCancel: () {},
                      onConfirm: (d) => selection = d)))),
    ));
    await t.pumpAndSettle();
    expect(
        t
            .widget<IconButton>(find.ancestor(
                of: find.byTooltip('上个月'), matching: find.byType(IconButton)))
            .onPressed,
        isNull);
    await tap(t, find.byTooltip('下个月'));
    await tap(t, find.text('确定'));
    expect(selection, DateTime(2028, 2, 29));
    await tap(t, find.byTooltip('上个月'));
    await tap(t, find.text('确定'));
    expect(selection, DateTime(2028, 1, 31));
    await tap(t, find.byTooltip('下个月'));
    await tap(t, find.byTooltip('下个月'));
    expect(
        t
            .widget<IconButton>(find.ancestor(
                of: find.byTooltip('下个月'), matching: find.byType(IconButton)))
            .onPressed,
        isNull);
    await tap(t, find.text('确定'));
    expect(selection, DateTime(2028, 3, 12));
    expect(
        t
            .widget<InkWell>(find.byKey(const ValueKey('pick-day-2028-3-13')))
            .onTap,
        isNull);
  });
}
