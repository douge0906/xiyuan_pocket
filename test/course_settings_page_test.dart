import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/tools/course_table_settings_page.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/widgets/course_bg_color_picker.dart';
import 'package:xiyuan_pocket/widgets/course_style_preview.dart';

void main() {
  testWidgets('课表设置五个分组可切换且无布局异常', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.saveGuideSeen('course_export');
    await tester.pumpWidget(MaterialApp(
      home: CourseTableSettingsPage(
        onAddCourse: () {},
        onEditTime: () {},
        onSyncTodos: () {},
        onClearAll: () {},
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('课表设置'), findsOneWidget);
    expect(find.text('布局'), findsOneWidget);
    expect(find.text('预置方案'), findsNothing);
    expect(find.byType(CourseStylePreview), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('当前课表外观'), findsNothing);
    expect(tester.getSize(find.byType(ListView)).height, greaterThan(330));
    await tester.tap(find.byTooltip('收起预览'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseStylePreview), findsNothing);
    expect(tester.getSize(find.byType(ListView)).height, greaterThan(480));
    await tester.tap(find.byTooltip('展开预览'));
    await tester.pumpAndSettle();

    for (final (tab, section) in const [
      ('配色', '配色和背景'),
      ('方案', '当前课表外观'),
      ('课程卡', '形状与间距'),
      ('数据', '课程管理'),
      ('布局', '网格与显示'),
    ]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(find.text(section), findsOneWidget);
      if (tab == '布局') {
        final dateHeight = find.text('日期栏高度');
        await tester.scrollUntilVisible(
          dateHeight,
          100,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(dateHeight, findsOneWidget);
      }
      expect(tester.takeException(), isNull, reason: '切换到 $tab 时异常');
    }
  });

  testWidgets('背景色即时预览，拖完才提交并同步外部颜色', (tester) async {
    var changes = 0;
    var commits = 0;
    Widget subject(int color) => MaterialApp(
          home: Scaffold(
            body: CourseBgColorPicker(
              initial: color,
              onChanged: (_) => changes++,
              onColorCommitted: () => commits++,
            ),
          ),
        );
    await tester.pumpWidget(subject(0xFFF6F0FA));
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(changes, greaterThan(0));
    expect(commits, 0);
    await gesture.up();
    await tester.pump();
    expect(commits, 1);

    await tester.pumpWidget(subject(0x40667788));
    expect(tester.widget<Slider>(slider).value, closeTo(0.25, 0.01));
  });
}
