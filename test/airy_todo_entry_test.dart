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
      await tap(t, find.text(S.tr('每周')));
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
