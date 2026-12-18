import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/add_todo_dialog.dart';
import 'package:xiyuan_pocket/pages/course/course_form_sheet.dart';
import 'package:xiyuan_pocket/pages/home_layout_settings_page.dart';
import 'package:xiyuan_pocket/pages/tools/exam_query_page.dart';
import 'package:xiyuan_pocket/pages/weather_page.dart';
import 'package:xiyuan_pocket/services/home_prefs.dart';
import 'package:xiyuan_pocket/services/weather_service.dart';
import 'package:xiyuan_pocket/widgets/entry_dialog.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WeatherService.latest.value = null;
  });

  Future<void> narrow(WidgetTester tester, Widget child,
      {bool dark = false}) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, content) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.35)),
          child: content!,
        ),
        home: child,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('首页引导覆盖外层导航，关闭后才可拖动，排序与隐藏独立持久化', (tester) async {
    await HomePrefs.ensureLoaded();
    var pressed = false;
    await narrow(
        tester,
        Scaffold(
          body: const HomeLayoutSettingsPage(),
          bottomNavigationBar: TextButton(
            onPressed: () => pressed = true,
            child: const Text('外层导航'),
          ),
        ));
    expect(find.text('首页由你排列'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('外层导航')));
    await tester.pumpAndSettle();
    expect(pressed, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('首页由你排列'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外层导航'));
    expect(pressed, isTrue);
    final drag = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.drag_handle_rounded).first));
    await tester.pump();
    await drag.moveBy(const Offset(0, 105));
    await tester.pump(const Duration(milliseconds: 350));
    await drag.up();
    await tester.pumpAndSettle();
    final order = HomePrefs.order;
    expect(order.first, isNot(HomePrefs.idHeader));
    await HomePrefs.setShown(order.first, false);
    await HomePrefs.ensureLoaded();
    expect(HomePrefs.order, order);
    expect(HomePrefs.isShown(order.first), isFalse);
    expect(tester.takeException(), isNull);
  });

  test('首页排序清理重复、无效项并补齐缺少的项目', () async {
    SharedPreferences.setMockInitialValues({
      'home_section_order': ['weather', 'bad', 'weather', 'todos'],
    });
    await HomePrefs.ensureLoaded();
    expect(HomePrefs.order,
        ['weather', 'todos', 'header', 'weekStrip', 'overview']);
  });

  testWidgets('窄屏新增待办保留每周与优先级选项，打开键盘后可保存', (tester) async {
    await narrow(
        tester,
        Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => AddTodoDialog.show(context),
                      child: const Text('打开')),
                )),
        dark: true);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '报告');
    await tester.ensureVisible(find.text('每周'));
    await tester.tap(find.text('每周'));
    await tester.pumpAndSettle();
    expect(find.text('紧急'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('考试引导只在确认后退出，填写不全保留输入', (tester) async {
    const secure =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secure, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(secure, null));
    await narrow(tester, const ExamQueryPage());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('知道了'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('手动添加考试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(EntryDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '概率统计');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('添加'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('请选择考试日期'), findsOneWidget);
    expect(find.text('概率统计'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(EntryDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('课程表单只有一个标题', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => showCourseFormSheet(context,
                        onSave: (_) {}, onDelete: (_) {}),
                    child: const Text('打开'),
                  ),
                ))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('添加课程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final daytime in [true, false]) {
    testWidgets('天气顶部与预报颜色统一，适配窄屏大字，白天=$daytime', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('xiyuan/weather'),
          (call) async => <String, int>{});
      final now = WeatherService.nowWuxi;
      final date = DateTime(now.year, now.month, now.day);
      final snapshot = WeatherSnapshot(
        source: '和风天气',
        credits: const [
          WeatherSnapshot.qweatherUrl,
          'QWeather',
          'QWeather Developers License'
        ],
        rainTime: DateTime.now(),
        rain: [
          {'time': now.toIso8601String().substring(0, 16), 'mm': 0.5}
        ],
        temp: -12,
        feelsLike: -18,
        humidity: 81,
        wind: 12,
        code: 3,
        isDay: daytime,
        updatedAt: DateTime.now(),
        days: [
          WeatherDay(date: date, high: 11, low: -12, code: 55, rainChance: 100),
        ],
        hours: [
          WeatherHour(
              time: date.add(Duration(hours: now.hour + 1)),
              temp: -12,
              code: 3,
              rainChance: 100),
        ],
      );
      SharedPreferences.setMockInitialValues(
          {'weather_cache_v4': jsonEncode(snapshot.toJson())});
      await narrow(tester, const WeatherPage(), dark: daytime);
      expect(find.textContaining('来源 · 和风天气'), findsWidgets);
      expect(find.byTooltip('天气设置'), findsOneWidget);
      expect(find.text('校园生活提醒'), findsOneWidget);
      final expected = daytime ? Brightness.light : Brightness.dark;
      for (final label in ['无锡学院附近', '未来 24 小时', '未来 7 天']) {
        await tester.scrollUntilVisible(find.text(label), 160,
            scrollable: find.byType(Scrollable).first, maxScrolls: 12);
        expect(Theme.of(tester.element(find.text(label))).brightness, expected);
      }
      await tester.ensureVisible(find.text('折线'));
      await tester.tap(find.text('折线'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
