import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/message/inbox_settings.dart';
import 'package:xiyuan_pocket/pages/message_settings_page.dart';
import 'package:xiyuan_pocket/pages/widget_hub_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/design_style_picker.dart';
import 'package:xiyuan_pocket/widgets/settings_rows.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppLocale.current = AppLanguage.zh;
  });

  Future<void> pump(WidgetTester t, Widget page,
      {double width = 360, double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 950);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: page,
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('通用设置的开关和跳转行同高，短值不占去标题的一半空间', (t) async {
    await pump(
        t,
        Scaffold(
            body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SettingsCard(children: [
                  SettingsEntryRow(
                      icon: Icons.settings,
                      title: '点击组件时打开',
                      value: '课表',
                      onTap: () {}),
                  SettingsInlineRow(
                      icon: Icons.sync,
                      title: '同步',
                      trailing: Switch(value: false, onChanged: (_) {})),
                ]))),
        width: 320,
        scale: 1.3);
    expect(t.getSize(find.byType(SettingsEntryRow)).height,
        t.getSize(find.byType(SettingsInlineRow)).height);
    expect(t.getSize(find.text('点击组件时打开')).height,
        t.getSize(find.text('同步')).height);
  });

  testWidgets('消息入口、开关和跳转项在各风格下同列，阅读偏好和关键词对齐', (t) async {
    for (final style in AppDesignStyle.values) {
      AppTheme.setDesignStyle(style);
      await pump(t, const MessageSettingsPage());
      final labels = ['阅读与栏目', '每次进入自动更新', '栏目样式', '最多同步条数'];
      final centers =
          labels.map((label) => t.getCenter(find.text(label)).dy).toList();
      for (var i = 1; i < labels.length; i++) {
        expect(t.getTopLeft(find.text(labels[i])).dx,
            t.getTopLeft(find.text(labels.first)).dx);
        expect(
            centers[i] - centers[i - 1], closeTo(centers[1] - centers[0], 0.1));
      }
      await pump(t, const InboxSettings(), width: 320, scale: 1.3);
      for (final title in ['屏蔽关键词', '正文字号', '每日汇总天数', '消息免打扰']) {
        expect(t.getTopLeft(find.text(title)).dx,
            t.getTopLeft(find.text('关注关键词')).dx);
      }
    }
  });

  testWidgets('桌面小组件窄屏大字时同行标题、尺寸和卡底对齐', (t) async {
    await pump(t, const WidgetHubPage(), width: 324, scale: 1.4);
    final left = find.text('校园卡余额'), right = find.text('倒数日');
    final leftCard =
        find.ancestor(of: left, matching: find.byType(InkWell)).first;
    final rightCard =
        find.ancestor(of: right, matching: find.byType(InkWell)).first;
    expect(t.getTopLeft(left).dy, t.getTopLeft(right).dy);
    expect(t.getBottomLeft(leftCard).dy, t.getBottomLeft(rightCard).dy);
    expect(
        t
            .getBottomLeft(
                find.descendant(of: leftCard, matching: find.text('2×1')))
            .dy,
        t
            .getBottomLeft(
                find.descendant(of: rightCard, matching: find.text('2×2')))
            .dy);
  });

  testWidgets('两列风格预览自适应换行，Native 材质选择仍在其下方', (t) async {
    await pump(
        t,
        Scaffold(
            body: SingleChildScrollView(
                child: DesignStylePicker(
                    selected: AppDesignStyle.native, onChanged: (_) {}))),
        width: 268,
        scale: 1.25);
    Finder card(AppDesignStyle style) =>
        find.byKey(ValueKey('style-${style.id}'));
    for (var i = 1; i < AppDesignStyle.values.length; i += 2) {
      final left = t.getRect(card(AppDesignStyle.values[i - 1]));
      final right = t.getRect(card(AppDesignStyle.values[i]));
      expect(left.top, right.top);
      expect(left.bottom, right.bottom);
    }
    expect(t.getTopLeft(find.text(NativeFinish.glass.label)).dy,
        greaterThan(t.getBottomLeft(card(AppDesignStyle.native)).dy));
  });
}
