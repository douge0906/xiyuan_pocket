import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/tool_model.dart';
import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/pages/home/home_cards.dart';
import 'package:xiyuan_pocket/services/data_wipe.dart';
import 'package:xiyuan_pocket/services/nav_prefs.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/app_card.dart';
import 'package:xiyuan_pocket/widgets/course_day_header.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass_tab_bar.dart';
import 'package:xiyuan_pocket/widgets/service_tile.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppTheme.setMode(ThemeMode.light);
    AppTheme.setRadiusScale(AppTheme.defaultRadiusScale);
  });

  group('AppDesignStyle & DesignTokens 规范数值锁', () {
    test('枚举 id 编解码与兜底回落 classic', () {
      for (final s in AppDesignStyle.values) {
        expect(AppDesignStyle.fromId(s.id), s);
      }
      expect(AppDesignStyle.fromId(null), AppDesignStyle.classic);
      expect(AppDesignStyle.fromId(''), AppDesignStyle.classic);
      expect(AppDesignStyle.fromId('unknown-style'), AppDesignStyle.classic);
    });

    test('Native 令牌严格匹配 iOS 26 / 0kzh/glisse 液态玻璃规范', () {
      final light = DesignTokens.of(AppDesignStyle.native, isDark: false);
      final dark = DesignTokens.of(AppDesignStyle.native, isDark: true);

      expect(light.canvas, const Color(0xFFEEF3FA));
      expect(dark.canvas, const Color(0xFF080C15));
      expect(light.accent, const Color(0xFF0088FF));
      expect(dark.accent, const Color(0xFF0A94FF));
      expect(light.ctaFill, const Color(0xFF0088FF));
      for (final t in [light, dark]) {
        expect(t.ctaForeground.computeLuminance(),
            lessThan(t.ctaFill.computeLuminance()));
      }
      expect(light.radiusMd, 24);
      expect(light.radiusLg, 26);
      expect(light.radiusHero, 28);
      expect(light.figureWeight, FontWeight.w500);
      expect(light.useBareIcons, isTrue);
      expect(light.usesGlassPanels, isTrue);
      expect(light.hasAtmosphereBackdrop, isTrue);
      expect(light.navStyle, DesignNavStyle.nativeFloatingGlass);
    });

    test('Stompbox Gig 令牌严格匹配 docs/design/styles/stompbox-gig.md', () {
      final light = DesignTokens.of(AppDesignStyle.stompboxGig, isDark: false);

      expect(light.canvas, const Color(0xFFF4F0E4));
      expect(light.ink, const Color(0xFF111111));
      expect(light.ctaFill, const Color(0xFF111111));
      expect(light.ctaForeground, const Color(0xFFFFD21F));
      expect(light.radiusSm, 0);
      expect(light.radiusMd, 0);
      expect(light.radiusLg, 0);
      expect(light.radiusPedal, 10);
      expect(light.allowRadiusScaling, isFalse);
      expect(light.useHardShadow, isTrue);
      expect(light.cardShadows.first.blurRadius, 0);
      expect(light.navStyle, DesignNavStyle.stompboxBrutalistSlab);
    });

    test('Even Keel 令牌严格匹配扎染拼接配色规范', () {
      final light = DesignTokens.of(AppDesignStyle.evenKeel, isDark: false);
      final dark = DesignTokens.of(AppDesignStyle.evenKeel, isDark: true);

      expect(light.canvas, const Color(0xFFFDF8F0));
      expect(dark.canvas, const Color(0xFF110D20));
      expect(light.heroFill, const Color(0xFF171033));
      expect(light.accent, const Color(0xFF5B3DFF));
      expect(dark.accent, const Color(0xFF8C72FF));
      expect(light.ctaFill, const Color(0xFFFF2E88));
      expect(light.success, const Color(0xFF0EDB94));
      expect(light.danger, const Color(0xFFFF2E88));
      expect(light.hasCardBorder, isFalse);
      expect(light.hasAtmosphereBackdrop, isTrue);
      expect(light.accentPalette.length, 6);
      expect(light.radiusSm, 15);
      expect(light.radiusMd, 26);
      expect(light.radiusLg, 28);
      expect(light.radiusHero, 32);
      expect(light.splitDecimals, isTrue);
      expect(light.navStyle, DesignNavStyle.evenKeelFloatingDock);
    });
  });

  group('AppTheme 切换、持久化与清空复位', () {
    test('切换风格会通知 styleNotifier 并驱动 ThemeData 与圆角更新', () {
      var fired = 0;
      void listener() => fired++;
      AppTheme.styleNotifier.addListener(listener);

      AppTheme.setDesignStyle(AppDesignStyle.native);
      expect(fired, 1);
      expect(
          AppTheme.lightTheme.scaffoldBackgroundColor, const Color(0xFFEEF3FA));
      expect(AppTheme.radiusMd, 24);
      expect(AppTheme.radiusLg, 26);

      AppTheme.setDesignStyle(AppDesignStyle.stompboxGig);
      AppTheme.setRadiusScale(1.6);
      expect(AppTheme.radiusSm, 0);
      expect(AppTheme.radiusMd, 0);
      expect(AppTheme.radiusLg, 0);
      expect(
          AppTheme.lightTheme.scaffoldBackgroundColor, const Color(0xFFF4F0E4));

      AppTheme.setDesignStyle(AppDesignStyle.evenKeel);
      AppTheme.setRadiusScale(1.0);
      expect(
          AppTheme.lightTheme.scaffoldBackgroundColor, const Color(0xFFFDF8F0));
      expect(
          AppTheme.darkTheme.scaffoldBackgroundColor, const Color(0xFF110D20));
      expect(AppTheme.radiusLg, 28);

      AppTheme.setDesignStyle(AppDesignStyle.classic);
      expect(AppTheme.radiusSm, 12);
      expect(AppTheme.radiusMd, 14);
      expect(AppTheme.radiusLg, 20);

      AppTheme.styleNotifier.removeListener(listener);
    });

    test('StorageService 读写与 DataWipe.wipeAll 复位到 classic', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await StorageService.loadDesignStyle(), AppDesignStyle.classic.id);

      await StorageService.saveDesignStyle(AppDesignStyle.evenKeel.id);
      expect(await StorageService.loadDesignStyle(), 'even-keel');

      AppTheme.setDesignStyle(AppDesignStyle.evenKeel);
      await DataWipe.wipeAll();

      expect(AppTheme.designStyle, AppDesignStyle.classic);
      expect(await StorageService.loadDesignStyle(), AppDesignStyle.classic.id);
    });
  });

  group('组件与外观设置页全风格渲染', () {
    testWidgets('DisplaySettingsPage 展示四种风格并支持点击即时切换', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: DisplaySettingsPage()));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('界面设计风格'), findsOneWidget);
      expect(find.text('默认经典'), findsOneWidget);
      expect(find.text('Native 原生'), findsOneWidget);
      expect(find.text('Stompbox Gig'), findsOneWidget);
      expect(find.text('Even Keel'), findsOneWidget);

      await tester.tap(find.text('Native 原生'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.native);
      expect(await StorageService.loadDesignStyle(), 'native');

      await tester.tap(find.text('Stompbox Gig'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.stompboxGig);
      expect(await StorageService.loadDesignStyle(), 'stompbox-gig');

      await tester.tap(find.text('Even Keel'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.evenKeel);
      expect(await StorageService.loadDesignStyle(), 'even-keel');

      expect(tester.takeException(), isNull);
    });

    testWidgets('核心卡片、首页概览与服务项在 4 套风格 × 明暗模式均零报错', (tester) async {
      const tool = ToolModel(
        id: 'grade_query',
        name: '成绩查询',
        icon: Icons.assessment_rounded,
        color: Color(0xFF3B82F6),
        group: 'study',
        badgeText: '新',
      );

      for (final style in AppDesignStyle.values) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          AppTheme.setDesignStyle(style);
          final isDark = brightness == Brightness.dark;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
              home: Scaffold(
                body: StyleAtmosphereBackdrop(
                  scenic: true,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        HomeTodayOverview(
                          isDark: isDark,
                          loaded: true,
                          todayCourseCount: 4,
                          todoDone: 3,
                          todoTotal: 5,
                          nextExam: null,
                        ),
                        AppCard(
                          radius: AppTheme.radiusLg,
                          padding: const EdgeInsets.all(14),
                          child: const StyledAmountText(value: '¥ 128.45'),
                        ),
                        ServiceTile(tool: tool, onTap: () {}),
                        CourseDayHeader(
                          selectedWeek: 14,
                          todayWeekday: 5,
                          semesterStart: DateTime(2026, 9, 7),
                          onSemesterStartChanged: (_) {},
                          onWeekChanged: (_) {},
                          isDark: isDark,
                        ),
                        SizedBox(
                          width: 90,
                          height: 110,
                          child: CourseCardWidget(
                            course: Course(
                              id: 'c1',
                              name: '高等数学',
                              teacher: '张老师',
                              classroom: '信控楼302',
                              weekday: 5,
                              startSlot: 1,
                              endSlot: 2,
                              weeks: '1-16周',
                              colorValue: 0xFF3B82F6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull,
              reason: 'style=${style.id}, brightness=$brightness');
        }
      }
    });

    testWidgets('LiquidGlassSurface / Interactive / TabBar 交互与抬升透镜零报错',
        (tester) async {
      AppTheme.setDesignStyle(AppDesignStyle.native);
      var selected = NavPage.home;
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              extendBody: true,
              body: StyleAtmosphereBackdrop(
                scenic: true,
                child: Center(
                  child: LiquidGlassInteractive(
                    onTap: () => tapped = true,
                    builder: (_, ptr, press) => LiquidGlassSurface(
                      variant: LiquidGlassVariant.clear,
                      borderRadius: 24,
                      padding: const EdgeInsets.all(16),
                      pointerNorm: ptr,
                      pressStrength: press,
                      child: const Text('Liquid Glass Test'),
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: LiquidGlassTabBar(
                visible: NavPage.values,
                current: selected,
                onSelect: (p) => setState(() => selected = p),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(find.text('Liquid Glass Test'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(tapped, isTrue);

      final barBox = tester.getRect(find.byType(LiquidGlassTabBar));
      final gesture = await tester.startGesture(
        Offset(barBox.left + barBox.width * 0.2, barBox.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await gesture.moveTo(
        Offset(barBox.left + barBox.width * 0.6, barBox.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));

      expect(selected, isNot(NavPage.home));
      expect(tester.takeException(), isNull);
    });
  });
}
