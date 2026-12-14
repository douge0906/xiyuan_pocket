import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';

/// 「界面与显示」页的回归测试。
///
/// 🔴 曾经的崩溃：`_modePill` 返回 [Expanded]，调用方又套了一层 [Padding]
///    —— Expanded 跨过 ParentDataWidget 直接挂到 Row 上，违反 Flutter 的
///    ParentDataWidget 契约 → 运行时抛「Incorrect use of ParentDataWidget」
///    → **整页灰屏**（文字、字号、语言等选项全都显示不出来）。
///
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: DisplaySettingsPage()));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('🔴 页面能正常渲染，不抛 ParentDataWidget 异常', (tester) async {
    await pump(tester);

    expect(find.text('界面与显示'), findsOneWidget);
    expect(find.text('主题色'), findsOneWidget);
    expect(find.byType(Slider), findsWidgets);

    expect(tester.takeException(), isNull);
  });

  testWidgets('经典风格在窄屏可从引导直接打开手绘背景或跳到底色', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(340, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: const DisplaySettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('选择手绘背景').hitTestable(), findsOneWidget);
    await tester.tap(find.text('选择手绘背景'));
    await tester.pumpAndSettle();
    expect(find.textContaining('换底色时会保留图案'), findsOneWidget);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('调整背景色'));
    await tester.pumpAndSettle();
    expect(find.text('背景色').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日间、夜间与跟随系统互斥，并保存到下次启动', (tester) async {
    addTearDown(() => AppTheme.setMode(ThemeMode.light));
    await pump(tester);
    expect(find.text('夜间模式跟随系统'), findsOneWidget);
    for (final mode in [ThemeMode.system, ThemeMode.dark, ThemeMode.light]) {
      await tester.tap(mode == ThemeMode.system
          ? find.byType(Switch).first
          : find.text(mode == ThemeMode.light ? '日间模式' : '夜间模式'));
      await tester.pumpAndSettle();
      expect(AppTheme.currentMode, mode);
      expect((await StorageService.loadThemePreferences()).themeMode, mode);
      expect(tester.widget<Switch>(find.byType(Switch).first).value,
          mode == ThemeMode.system);
    }
  });

  testWidgets('界面与显示只保留界面风格和外观选项', (tester) async {
    await pump(tester);
    for (final name in ['课表个性化', '文字', '字体', '字号', '语言', '动效强度', '振动强度']) {
      expect(find.text(name), findsNothing);
    }
    expect(find.text('主题与背景'), findsOneWidget);
    expect(find.text('界面设计风格'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
