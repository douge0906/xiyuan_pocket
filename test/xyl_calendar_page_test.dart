// 校历页渲染守门（2026-12-11）：表格是固定行高 36 的密集网格，
// 浅色/深色、小屏、大字体四种组合下都容易溢出。这里把它们钉死。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xiyuan_pocket/pages/tools/xyl_calendar_page.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

Future<void> _pump(
  WidgetTester tester, {
  required Size logical,
  required ThemeData theme,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = Size(logical.width * 3, logical.height * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: const XylCalendarPage(),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  final cases = <String, ({Size size, ThemeData theme, double scale})>{
    '浅色常规屏 390x844': (
      size: const Size(390, 844),
      theme: AppTheme.lightTheme,
      scale: 1.0
    ),
    '深色常规屏 390x844': (
      size: const Size(390, 844),
      theme: AppTheme.darkTheme,
      scale: 1.0
    ),
    '浅色小屏 320x640': (
      size: const Size(320, 640),
      theme: AppTheme.lightTheme,
      scale: 1.0
    ),
    '浅色大字体 1.3': (
      size: const Size(360, 780),
      theme: AppTheme.lightTheme,
      scale: 1.3
    ),
  };

  for (final entry in cases.entries) {
    testWidgets('不溢出：${entry.key}', (tester) async {
      await _pump(
        tester,
        logical: entry.value.size,
        theme: entry.value.theme,
        textScale: entry.value.scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('无锡学院校历'), findsOneWidget);
      // 第一学期末是寒假行，数据没被改动
      expect(find.text('寒假'), findsWidgets);
    });
  }

  testWidgets('切到第二学期仍然是完整校历', (tester) async {
    await _pump(tester,
        logical: const Size(390, 844), theme: AppTheme.lightTheme);
    await tester.tap(find.text('第二学期'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('暑假'), findsWidgets);
  });
}
