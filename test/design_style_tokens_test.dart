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
import 'package:xiyuan_pocket/widgets/edge_magnetic_nav_island.dart';
import 'package:xiyuan_pocket/widgets/ink_drop_theme_flip.dart';
import 'package:xiyuan_pocket/widgets/liquid_chrome.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass_tab_bar.dart';
import 'package:xiyuan_pocket/widgets/native_atmosphere_cache.dart';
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

    test('Native 令牌严格匹配液态铬金属胶囊相位仪（Liquid Chrome Phase Pill）规范', () {
      final light = DesignTokens.of(AppDesignStyle.native, isDark: false);
      final dark = DesignTokens.of(AppDesignStyle.native, isDark: true);

      expect(light.canvas, const Color(0xFFECE8E4));
      expect(dark.canvas, const Color(0xFF07090E));
      expect(light.accent, const Color(0xFF4E6890));
      expect(dark.accent, const Color(0xFF8599B8));
      expect(light.ctaFill, const Color(0xFF0E121A));
      expect(light.ctaForeground, const Color(0xFFF5F2F0));
      expect(dark.ctaFill, const Color(0xFFE6E2DE));
      expect(dark.ctaForeground, const Color(0xFF0A0D14));
      expect(light.radiusMd, 22);
      expect(light.radiusLg, 26);
      expect(light.radiusHero, 28);
      expect(light.figureWeight, FontWeight.w600);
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

    test('Bisque Drip 令牌严格匹配 docs/design/styles/bisque-drip.md', () {
      final light = DesignTokens.of(AppDesignStyle.bisqueDrip, isDark: false);
      final dark = DesignTokens.of(AppDesignStyle.bisqueDrip, isDark: true);

      expect(light.canvas, const Color(0xFFE7DCCB));
      expect(light.surface, const Color(0xFFF4EDE1));
      expect(light.well, const Color(0xFFD3C3AC));
      expect(light.hairline, const Color(0xFFC9B9A2));
      expect(light.ink, const Color(0xFF2A211B));
      expect(light.accent, const Color(0xFFCC6328));
      expect(light.ctaFill, const Color(0xFF2A211B));
      expect(light.ctaForeground, const Color(0xFFFBF5E9));
      expect(light.radiusLg, 24);
      expect(light.borderWidth, 0.75);
      expect(light.hasAtmosphereBackdrop, isTrue);
      expect(light.navStyle, DesignNavStyle.bisqueDripFloatingPill);

      expect(dark.canvas, const Color(0xFF1F1915));
      expect(dark.surface, const Color(0xFF2A231D));
      expect(dark.ink, const Color(0xFFF2EADC));
    });

    test('Stub Club 令牌严格匹配 docs/design/styles/stub-club.md', () {
      final light = DesignTokens.of(AppDesignStyle.stubClub, isDark: false);

      expect(light.canvas, const Color(0xFFF3ECDD));
      expect(light.well, const Color(0xFFE8DEC8));
      expect(light.ink, const Color(0xFF1D1A16));
      expect(light.accent, const Color(0xFFE4472B));
      expect(light.ctaFill, const Color(0xFF1D1A16));
      expect(light.radiusLg, 14);
      expect(light.borderWidth, 1.5);
      expect(light.allowRadiusScaling, isFalse);
      expect(light.useHardShadow, isFalse);
      expect(light.cardShadows, isEmpty);
      expect(light.navStyle, DesignNavStyle.stubClubInkSlab);
    });

    test('Lilac Bento 令牌严格匹配 docs/design/styles/lilac-bento.md', () {
      final light = DesignTokens.of(AppDesignStyle.lilacBento, isDark: false);

      expect(light.canvas, const Color(0xFFEEE8FF));
      expect(light.surface, const Color(0xFFFFFDF8));
      expect(light.ink, const Color(0xFF161320));
      expect(light.accent, const Color(0xFFFF5A3C));
      expect(light.accentWash, const Color(0xFFD7F25A));
      expect(light.radiusSm, 22);
      expect(light.radiusLg, 26);
      expect(light.borderWidth, 2.5);
      expect(light.allowRadiusScaling, isFalse);
      expect(light.useHardShadow, isTrue);
      expect(light.cardShadows.first.offset, const Offset(4, 5));
      expect(light.cardShadows.first.blurRadius, 0);
      expect(light.navStyle, DesignNavStyle.lilacBentoInkCapsule);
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
          AppTheme.lightTheme.scaffoldBackgroundColor, const Color(0xFFECE8E4));
      expect(AppTheme.radiusMd, 22);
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
    testWidgets('DisplaySettingsPage 展示七种风格并支持点击即时切换', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1000, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: DisplaySettingsPage()));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('界面设计风格'), findsOneWidget);
      expect(find.text('默认经典'), findsOneWidget);
      expect(find.text('Native 原生'), findsOneWidget);
      expect(find.text('Stompbox Gig'), findsOneWidget);
      expect(find.text('Even Keel'), findsOneWidget);
      expect(find.text('Bisque Drip'), findsOneWidget);
      expect(find.text('Stub Club'), findsOneWidget);
      expect(find.text('Lilac Bento'), findsOneWidget);

      await tester.tap(find.text('Native 原生'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.native);
      expect(await StorageService.loadDesignStyle(), 'native');

      await tester.tap(find.text('Bisque Drip'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.bisqueDrip);
      expect(await StorageService.loadDesignStyle(), 'bisque-drip');

      await tester.tap(find.text('Stub Club'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.stubClub);
      expect(await StorageService.loadDesignStyle(), 'stub-club');

      await tester.tap(find.text('Lilac Bento'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(AppTheme.designStyle, AppDesignStyle.lilacBento);
      expect(await StorageService.loadDesignStyle(), 'lilac-bento');

      // 界面与显示页可直接切换导航栏形态
      expect(find.text('导航栏形态'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('display-nav-edge_magnetic_island')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(NavPrefs.mode, NavBarMode.edgeMagneticIsland);

      await tester.tap(
        find.byKey(const ValueKey<String>('display-nav-bottom_bar')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(NavPrefs.mode, NavBarMode.bottomBar);

      expect(tester.takeException(), isNull);
    });

    testWidgets('核心卡片、首页概览与服务项在 7 套风格 × 明暗模式均零报错', (tester) async {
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

    testWidgets('EdgeMagneticNavIsland 右缘磁吸滑动切页与全风格渲染零报错', (tester) async {
      await tester.binding.setSurfaceSize(const Size(402, 874));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final style in AppDesignStyle.values) {
        AppTheme.setDesignStyle(style);
        var current = NavPage.home;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(child: Text('Tab: ${current.id}')),
                    EdgeMagneticNavIsland(
                      visible: NavPage.values,
                      current: current,
                      enableIdleBreathing: false,
                      onSelect: (p) => setState(() => current = p),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        // 模拟从屏幕右缘按住并向下磁吸滑动后松手切页
        final g = await tester.startGesture(const Offset(394, 490));
        await tester.pump(const Duration(milliseconds: 80));
        await g.moveTo(const Offset(360, 594));
        await tester.pump(const Duration(milliseconds: 120));
        await g.up();
        await tester.pump(const Duration(milliseconds: 450));

        expect(current, isNot(NavPage.home), reason: 'style=${style.id}');
        expect(tester.takeException(), isNull, reason: 'style=${style.id}');
      }
    });

    testWidgets('BottomMagneticNavDock 常驻显示、全风格明暗零报错、磁吸滑动切页与静置零帧',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final style in AppDesignStyle.values) {
        for (final isDark in [false, true]) {
          AppTheme.setDesignStyle(style);
          AppTheme.setMode(isDark ? ThemeMode.dark : ThemeMode.light);
          var current = NavPage.home;

          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey((style, isDark)),
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
              home: StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  extendBody: true,
                  body: Center(child: Text('Tab: ${current.id}')),
                  bottomNavigationBar: BottomMagneticNavDock(
                    visible: NavPage.values,
                    current: current,
                    onSelect: (p) => setState(() => current = p),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          // 常驻底栏初始静置时不得有常驻调度帧
          expect(
            tester.binding.transientCallbackCount,
            0,
            reason: 'idle frame leak for style=${style.id}, dark=$isDark',
          );

          final rect = tester.getRect(find.byType(BottomMagneticNavDock));
          expect(rect.height, greaterThanOrEqualTo(48));
          expect(rect.height, lessThanOrEqualTo(56));

          // 按住左侧滑动到右侧并抬手，验证磁吸滑动切页与正常回落静置
          final g = await tester.startGesture(
            Offset(rect.left + 48, rect.center.dy),
          );
          await tester.pump(const Duration(milliseconds: 60));
          await g.moveTo(Offset(rect.right - 48, rect.center.dy - 12));
          await tester.pump(const Duration(milliseconds: 100));
          await g.up();
          await tester.pumpAndSettle();

          expect(current, NavPage.values.last,
              reason: 'style=${style.id}, dark=$isDark');
          expect(tester.binding.transientCallbackCount, 0,
              reason: 'post-settle frame leak for style=${style.id}');
          expect(tester.takeException(), isNull,
              reason: 'style=${style.id}, dark=$isDark');
        }
      }
    });

    test('NavPrefs.mode 默认底栏且支持持久化切换与复位', () async {
      SharedPreferences.setMockInitialValues({});
      await NavPrefs.reset();
      expect(NavPrefs.mode, NavBarMode.bottomBar);
      expect(NavPrefs.useEdgeMagneticIsland, isFalse);

      await NavPrefs.setMode(NavBarMode.edgeMagneticIsland);
      expect(NavPrefs.mode, NavBarMode.edgeMagneticIsland);
      expect(NavPrefs.useEdgeMagneticIsland, isTrue);

      // 模拟冷启动重读
      NavPrefs.modeNotifier.value = NavBarMode.bottomBar;
      await NavPrefs.ensureLoaded();
      expect(NavPrefs.mode, NavBarMode.edgeMagneticIsland);

      await NavPrefs.reset();
      expect(NavPrefs.mode, NavBarMode.bottomBar);
    });

    testWidgets('LiquidChromePhasePill 横向拖拽调相与点击涟漪零报错', (tester) async {
      AppTheme.setDesignStyle(AppDesignStyle.native);
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: LiquidChromePhasePill(
                  enableAutoLoop: false,
                  onTap: () => tapped = true,
                  child: const SizedBox(
                    height: 60,
                    child: Center(child: Text('Chrome Pill')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      // 横向拖拽擦洗相位
      final pillRect = tester.getRect(find.byType(LiquidChromePhasePill));
      final drag = await tester.startGesture(pillRect.center);
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveTo(pillRect.center + const Offset(80, 0));
      await tester.pump(const Duration(milliseconds: 80));
      await drag.up();
      await tester.pump(const Duration(milliseconds: 200));

      // 轻点落下液态铬涟漪
      await tester.tap(find.text('Chrome Pill'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('InkDropThemeFlipHost 风格与明暗切换零报错', (tester) async {
      var applied = false;
      await tester.pumpWidget(
        InkDropThemeFlipHost(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    InkDropThemeFlip.flip(() {
                      applied = true;
                      AppTheme.setDesignStyle(AppDesignStyle.bisqueDrip);
                    });
                  },
                  child: const Text('Flip Style'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Flip Style'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(applied, isTrue);
      expect(AppTheme.designStyle, AppDesignStyle.bisqueDrip);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Native 全系液态铬金属按钮与高斯模糊玻璃背景板明暗双态零报错', (tester) async {
      for (final isDark in [false, true]) {
        AppTheme.setDesignStyle(AppDesignStyle.native);
        AppTheme.setMode(isDark ? ThemeMode.dark : ThemeMode.light);
        var clicks = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: Scaffold(
              body: StyleAtmosphereBackdrop(
                scenic: true,
                child: Center(
                  child: LiquidChromeSurface(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton(
                          onPressed: () => clicks++,
                          child: const Text('Elevated'),
                        ),
                        FilledButton(
                          onPressed: () => clicks++,
                          child: const Text('Filled'),
                        ),
                        OutlinedButton(
                          onPressed: () => clicks++,
                          child: const Text('Outlined'),
                        ),
                        TextButton(
                          onPressed: () => clicks++,
                          child: const Text('TextBtn'),
                        ),
                        IconButton(
                          onPressed: () => clicks++,
                          icon: const Icon(Icons.settings_outlined),
                        ),
                        LiquidChromeMetalButton(
                          onTap: () => clicks++,
                          tone: LiquidChromeMetalTone.solid,
                          child: const Text('CustomChrome'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));

        // 原生铬面背景板使用预模糊氛围缓存，不得退回逐帧高斯模糊。
        expect(find.byType(NativeAtmosphereSampleBox), findsWidgets);
        expect(find.byType(BackdropFilter), findsNothing);
        await tester.tap(find.text('Elevated'));
        await tester.tap(find.text('Filled'));
        await tester.tap(find.text('Outlined'));
        await tester.tap(find.text('TextBtn'));
        await tester.tap(find.byIcon(Icons.settings_outlined));
        await tester.tap(find.text('CustomChrome'));
        await tester.pump(const Duration(milliseconds: 160));

        expect(clicks, 6, reason: 'isDark=$isDark');
        expect(tester.takeException(), isNull, reason: 'isDark=$isDark');
      }
    });
  });
}
