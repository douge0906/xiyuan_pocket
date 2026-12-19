import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';
import 'package:xiyuan_pocket/widgets/liquid_chrome.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

void _useChrome({bool dark = false}) {
  AppTheme.setNativeFinish(NativeFinish.chrome);
  AppTheme.setDesignStyle(AppDesignStyle.native);
  AppTheme.setMode(dark ? ThemeMode.dark : ThemeMode.light);
}

void main() {
  tearDown(() {
    AppTheme.setNativeFinish(NativeFinish.chrome);
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppTheme.setMode(ThemeMode.light);
  });

  testWidgets('液态铬表面在紧约束下铺满指定盒子；松约束仍按内容收缩', (tester) async {
    _useChrome();
    const hostKey = ValueKey('chrome-surface-host');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            key: hostKey,
            width: 220,
            height: 100,
            child: LiquidChromeSurface(
              borderRadius: 22,
              padding: const EdgeInsets.all(12),
              child: const SizedBox(width: 24, height: 16),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    final clip = find
        .descendant(
            of: find.byType(LiquidChromeSurface),
            matching: find.byType(ClipRRect))
        .first;
    final hostRect = tester.getRect(find.byKey(hostKey));
    final paintedRect = tester.getRect(clip);
    expect(paintedRect.left, closeTo(hostRect.left, 0.01));
    expect(paintedRect.top, closeTo(hostRect.top, 0.01));
    expect(paintedRect.width, closeTo(hostRect.width, 0.01),
        reason: '铬面背景与圆角须覆盖整个紧约束盒，不能缩成内容宽度');
    expect(paintedRect.height, closeTo(hostRect.height, 0.01),
        reason: '铬面背景与圆角须覆盖整个紧约束盒，不能缩成内容高度');

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: LiquidChromeSurface(
            borderRadius: 22,
            padding: const EdgeInsets.all(12),
            child: const SizedBox(width: 24, height: 16),
          ),
        ),
      ),
    ));
    await tester.pump();
    final loose = tester.getRect(find
        .descendant(
            of: find.byType(LiquidChromeSurface),
            matching: find.byType(ClipRRect))
        .first);
    expect(loose.width, closeTo(48, 0.01));
    expect(loose.height, closeTo(40, 0.01));
  });

  testWidgets('分组课表液态铬课卡铺满固定格，短课也不缩窄，左侧色条留在卡内', (tester) async {
    final margin = CourseStorage.blockMarginCache;
    final courses = [
      const Course(
        id: 'c-long',
        name: '算法设计与分析',
        teacher: '陆老师',
        classroom: 'D4思泉楼305',
        weekday: 5,
        startSlot: 1,
        endSlot: 2,
        weeks: '1-16周',
        colorValue: 0xFF3B82F6,
      ),
      const Course(
        id: 'c-short',
        name: '体育',
        weekday: 1,
        startSlot: 5,
        endSlot: 6,
        weeks: '1-16周',
        colorValue: 0xFF22C55E,
      ),
    ];
    for (final variant in const [
      (dark: false, cellW: 60.0, cellH: 124.0),
      (dark: true, cellW: 60.0, cellH: 124.0),
      (dark: false, cellW: 44.0, cellH: 108.0),
      (dark: true, cellW: 44.0, cellH: 108.0),
    ]) {
      _useChrome(dark: variant.dark);
      await tester.pumpWidget(MaterialApp(
        theme: variant.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        home: Scaffold(
          body: StyleAtmosphereBackdrop(
            scenic: true,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final course in courses)
                    SizedBox(
                      width: variant.cellW,
                      height: variant.cellH,
                      child: CourseCardWidget(course: course),
                    ),
                ],
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      final cards = find.byType(CourseCardWidget);
      expect(cards, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final card = cards.at(i);
        final cellRect = tester.getRect(card);
        final surfaceRect = tester.getRect(find
            .descendant(of: card, matching: find.byType(LiquidChromeSurface))
            .first);
        final visibleRect = tester.getRect(find
            .descendant(
                of: find.byType(LiquidChromeSurface).at(i),
                matching: find.byType(ClipRRect))
            .first);
        expect(surfaceRect.left, closeTo(cellRect.left + margin, 0.01));
        expect(surfaceRect.top, closeTo(cellRect.top + margin, 0.01));
        expect(surfaceRect.width, closeTo(variant.cellW - margin * 2, 0.01));
        expect(surfaceRect.height, closeTo(variant.cellH - margin * 2, 0.01));
        expect(visibleRect, surfaceRect,
            reason: '课程块可见表面须铺满其固定格内的铬面盒，不随文案长短缩放');

        final rail = find.descendant(
            of: card,
            matching: find.byWidgetPredicate((w) {
              if (w is! Container) return false;
              final d = w.decoration;
              return d is BoxDecoration &&
                  d.borderRadius == BorderRadius.circular(99) &&
                  d.color != null;
            }));
        expect(rail, findsOneWidget);
        final railRect = tester.getRect(rail);
        expect(railRect.left, closeTo(visibleRect.left + 3, 0.01));
        expect(railRect.top, closeTo(visibleRect.top + 8, 0.01));
        expect(railRect.bottom, closeTo(visibleRect.bottom - 8, 0.01));
        expect(railRect.left, greaterThanOrEqualTo(visibleRect.left));
        expect(railRect.right, lessThanOrEqualTo(visibleRect.right));
        expect(railRect.top, greaterThanOrEqualTo(visibleRect.top));
        expect(railRect.bottom, lessThanOrEqualTo(visibleRect.bottom),
            reason: '左侧强调条只能位于圆角铬面内部，不得向左侧或下方突出');
      }
    }
  });
}
