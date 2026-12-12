import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/display_settings_page.dart';

/// 「外观与字体」页的回归测试。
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

    expect(find.text('外观与字体'), findsOneWidget);
    expect(find.text('主题色'), findsOneWidget);
    expect(find.byType(Slider), findsWidgets);

    expect(tester.takeException(), isNull);
  });

  testWidgets('文字两项在本页，体感两项不在这里', (tester) async {
    await pump(tester);

    expect(find.text('字体'), findsOneWidget);
    expect(find.text('字号'), findsOneWidget);
    expect(find.text('语言'), findsNothing);
    expect(find.text('动效强度'), findsNothing, reason: '仍在「通用设置」');
    expect(find.text('振动反馈'), findsNothing, reason: '仍在「通用设置」，现名「振动强度」');
  });

  testWidgets('页面布局已移到设置首屏，本页集中显示主题与字体', (tester) async {
    await pump(tester);
    expect(find.text('课表个性化'), findsNothing);
    expect(find.text('主题与背景'), findsOneWidget);
    expect(find.text('文字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
