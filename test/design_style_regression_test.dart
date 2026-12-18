import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xiyuan_pocket/app.dart';
import 'package:xiyuan_pocket/main.dart' show loadAppearance, XiYuanToolboxApp;
import 'package:xiyuan_pocket/pages/home_page.dart';
import 'package:xiyuan_pocket/pages/countdown_page.dart';
import 'package:xiyuan_pocket/services/legal_consent.dart';
import 'package:xiyuan_pocket/widgets/home_week_strip.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/pages/home/home_cards.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/nav_prefs.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/course_style_preview.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass_tab_bar.dart';
import 'package:xiyuan_pocket/widgets/liquid_chrome.dart';
import 'package:xiyuan_pocket/widgets/bisque_drip_chrome.dart';
import 'package:xiyuan_pocket/widgets/stub_club_chrome.dart';
import 'package:xiyuan_pocket/widgets/lilac_bento_chrome.dart';
import 'package:xiyuan_pocket/widgets/edge_magnetic_nav_island.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    AppTheme.setNativeFinish(NativeFinish.chrome);
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppTheme.setMode(ThemeMode.light);
    AppTheme.setPrimary(AppTheme.defaultPrimary);
    AppLocale.current = AppLanguage.zh;
    CourseStorage.backgroundColorCache = null;
    CourseStorage.backgroundImageCache = '';
    CourseStorage.bgGradientCache = true;
  });

  test('Native 保存材质，老安装、损坏值仍用液态铬，切风格不串色', () async {
    for (final value in [null, 1, 'unknown', 'chrome', 'glass']) {
      SharedPreferences.setMockInitialValues({
        'ui_design_style_v1': 'native',
        if (value != null) 'ui_native_finish_v1': value,
      });
      await loadAppearance();
      expect(AppTheme.designStyle, AppDesignStyle.native);
      expect(AppTheme.tokensFor(false).isNativeGlass, value == 'glass');
      expect(AppTheme.tokensFor(true).isNativeChrome, value != 'glass');
      final theme = AppTheme.darkTheme;
      AppTheme.setNativeFinish(
          value == 'glass' ? NativeFinish.chrome : NativeFinish.glass);
      expect(AppTheme.darkTheme, isNot(same(theme)));
      AppTheme.setDesignStyle(AppDesignStyle.classic);
      expect(AppTheme.tokensFor(false).isNativeGlass, isFalse);
      expect(AppTheme.tokensFor(false).isNativeChrome, isFalse);
    }
  });

  testWidgets('首页液态铬与磁吸提示静置后停止，点击可重新唤醒再停止', (tester) async {
    AppTheme.setDesignStyle(AppDesignStyle.native);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [
      const LiquidChromePhasePill(child: SizedBox(width: 260, height: 64)),
      EdgeMagneticNavIsland(
          visible: const [NavPage.home, NavPage.user],
          current: NavPage.home,
          onSelect: (_) {}),
    ]))));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 7));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.tap(find.byType(LiquidChromePhasePill));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('系统减弱动效时保留点击，首页及磁吸条都不空转', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                disableAnimations: true, size: Size(390, 840)),
            child: Scaffold(
                body: Stack(children: [
              LiquidChromePhasePill(
                  onTap: () => taps++,
                  child: const SizedBox(width: 260, height: 64)),
              EdgeMagneticNavIsland(
                  visible: const [NavPage.home, NavPage.user],
                  current: NavPage.home,
                  onSelect: (_) {}),
            ])))));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.tap(find.byType(LiquidChromePhasePill));
    await tester.pump();
    expect(taps, 1);
    expect(tester.binding.transientCallbackCount, 0);
  });

  test('冷启动恢复七种风格，旧版本、损坏值和未知风格回到经典', () async {
    for (final style in AppDesignStyle.values) {
      await StorageService.saveDesignStyle(style.id);
      AppTheme.setDesignStyle(AppDesignStyle.classic);
      await loadAppearance();
      expect(AppTheme.designStyle, style);
    }
    for (final value in [null, 5, 'other']) {
      SharedPreferences.setMockInitialValues({
        if (value != null) 'ui_design_style_v1': value,
      });
      AppTheme.setDesignStyle(AppDesignStyle.native);
      await loadAppearance();
      expect(AppTheme.designStyle, AppDesignStyle.classic);
    }
  });

  void size(WidgetTester tester, double width) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 690);
    tester.view.padding = const FakeViewPadding(bottom: 28);
    addTearDown(tester.view.reset);
  }

  Widget app(Widget child, {double scale = 1}) => MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: AppTheme.currentMode,
        themeAnimationDuration: Duration.zero,
        builder: (context, body) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: body!,
        ),
        home: child,
      );

  testWidgets('切换七种风格并往返课表，首页和浮层保持挂载', (tester) async {
    size(tester, 320);
    PackageInfo.setMockInitialValues(
        appName: '掌上锡院',
        packageName: 'test',
        version: '1.1.0',
        buildNumber: '74',
        buildSignature: '');
    SharedPreferences.setMockInitialValues({
      'user_remember_password': false,
      'onboarding_done_v1': true,
      'guide_seen_feature_home': true,
      'course_welcome_shown': true,
    });
    await LegalConsentService.accept();
    await NavPrefs.applyPreset(NavPreset.full);
    await tester.pumpWidget(const ProviderScope(child: XiYuanToolboxApp()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    final home = find.byType(HomePage, skipOffstage: false);
    final state = tester.state(home);
    for (final (style, finish) in [
      for (final style in AppDesignStyle.values) (style, NativeFinish.chrome),
      (AppDesignStyle.native, NativeFinish.glass),
    ]) {
      AppTheme.setNativeFinish(finish);
      AppTheme.setDesignStyle(style);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final pages = NavPrefs.visible.toList();
      await NavPrefs.setMode(NavBarMode.edgeMagneticIsland);
      await tester.pump();
      expect(find.byType(EdgeMagneticNavIsland), findsOneWidget);
      expect(tester.state(home), same(state));
      await NavPrefs.setMode(NavBarMode.bottomBar);
      await tester.pump();
      expect(find.byType(EdgeMagneticNavIsland), findsNothing);
      expect(NavPrefs.visible, pages);
      if (style == AppDesignStyle.native) {
        expect(
            find.byType(finish == NativeFinish.glass
                ? LiquidGlassTabBar
                : LiquidChromeDock),
            findsOneWidget);
      }
      for (final page in [...pages, NavPage.home]) {
        AppTabs.go(page);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        expect(AppTabs.currentPage, page);
        expect(tester.state(home), same(state));
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 35));
  });

  testWidgets('首页齿轮只管理首页，返回仍在首页，未登录页保留应用设置', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('wxxy/widget_status'),
            (_) async => <String, dynamic>{});
    size(tester, 390);
    PackageInfo.setMockInitialValues(
        appName: '掌上锡院',
        packageName: 'test',
        version: '1.1.0',
        buildNumber: '76',
        buildSignature: '');
    SharedPreferences.setMockInitialValues({
      'user_remember_password': false,
      'onboarding_done_v1': true,
      'guide_seen_feature_home': true,
      'guide_seen_login_tip': true,
      'guide_seen_home_reorder': true,
      'course_welcome_shown': true,
    });
    await LegalConsentService.accept();
    await NavPrefs.applyPreset(NavPreset.full);
    await tester.pumpWidget(const ProviderScope(child: XiYuanToolboxApp()));
    Future<void> finishTransition() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await finishTransition();
    for (final (style, finish) in [
      for (final style in AppDesignStyle.values) (style, NativeFinish.chrome),
      (AppDesignStyle.native, NativeFinish.glass),
    ]) {
      AppTheme.setNativeFinish(finish);
      AppTheme.setDesignStyle(style);
      await finishTransition();
      expect(find.text('锡小鹿 · 今日提醒').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('首页个性化').first);
      await finishTransition();
      expect(AppTabs.currentPage, NavPage.home);
      expect(find.text('首页个性化'), findsOneWidget);
      expect(find.text('界面与显示'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await finishTransition();
      expect(AppTabs.currentPage, NavPage.home);
      expect(find.byTooltip('首页个性化'), findsOneWidget);
    }
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppTabs.goUser();
    await finishTransition();
    await tester.tap(find.byKey(const ValueKey('login-settings')));
    await finishTransition();
    expect(find.text('通用'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 35));
  });

  testWidgets('极简模式从倒数日小组件直达，恢复服务页不再误开', (tester) async {
    size(tester, 390);
    const channel = MethodChannel('wxxy/launch_route');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            call.method == 'getInitialRoute' ? 'homewidget://countdown' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({
      'onboarding_done_v1': true,
      'guide_seen_feature_home': true,
      'course_welcome_shown': true,
      'guide_seen_login_tip': true,
      'user_remember_password': false,
    });
    await LegalConsentService.accept();
    await NavPrefs.applyPreset(NavPreset.minimal);
    await tester.pumpWidget(const ProviderScope(child: XiYuanToolboxApp()));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await settle();
    expect(find.byType(CountdownPage), findsOneWidget);
    expect(AppTabs.pendingOpenCountdown, isFalse);
    expect(NavPrefs.visible, isNot(contains(NavPage.service)));
    await tester.binding.handlePopRoute();
    await settle();
    await NavPrefs.applyPreset(NavPreset.full);
    AppTabs.goService();
    await settle();
    expect(find.byType(CountdownPage), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 35));
  });

  testWidgets('液态玻璃底栏只响应首个触点，取消后可以重新选择', (tester) async {
    size(tester, 320);
    AppTheme.setDesignStyle(AppDesignStyle.native);
    final picks = <NavPage>[];
    await tester.pumpWidget(app(Scaffold(
      bottomNavigationBar: LiquidGlassTabBar(
        visible: NavPage.values,
        current: NavPage.values.first,
        onSelect: picks.add,
      ),
    )));
    final bar = tester.getRect(find.byType(LiquidGlassTabBar));
    final left = bar.topLeft + const Offset(42, 30);
    final right = bar.topRight + const Offset(-42, 30);
    final first = await tester.startGesture(left, pointer: 1);
    final second = await tester.startGesture(right, pointer: 2);
    await second.up();
    expect(picks, [NavPage.values.first]);
    await first.moveTo(right);
    await first.cancel();
    await tester.tapAt(left);
    expect(picks,
        [NavPage.values.first, NavPage.values.last, NavPage.values.first]);
    await tester.pumpAndSettle();
  });

  testWidgets('液态铬底栏只响应首个触点，取消后可以重新选择', (tester) async {
    size(tester, 320);
    AppTheme.setDesignStyle(AppDesignStyle.native);
    final picks = <NavPage>[];
    await tester.pumpWidget(app(Scaffold(
      bottomNavigationBar: LiquidChromeDock(
        visible: NavPage.values,
        current: NavPage.values.first,
        onSelect: picks.add,
      ),
    )));
    final bar = tester.getRect(find.byType(LiquidChromeDock));
    final left = bar.topLeft + const Offset(42, 30);
    final right = bar.topRight + const Offset(-42, 30);
    final first = await tester.startGesture(left, pointer: 1);
    final second = await tester.startGesture(right, pointer: 2);
    await second.up();
    expect(picks, [NavPage.values.first]);
    await first.moveTo(right);
    await first.cancel();
    await tester.tapAt(left);
    expect(picks,
        [NavPage.values.first, NavPage.values.last, NavPage.values.first]);
    await tester.pumpAndSettle();
  });

  testWidgets('七套首页概览保留课表、待办和考试入口', (tester) async {
    size(tester, 320);
    for (final (style, finish) in [
      for (final style in AppDesignStyle.values) (style, NativeFinish.chrome),
      (AppDesignStyle.native, NativeFinish.glass),
    ]) {
      AppTheme.setNativeFinish(finish);
      AppTheme.setDesignStyle(style);
      final picks = <int>[];
      await tester.pumpWidget(app(
          Scaffold(
              body: SingleChildScrollView(
            child: HomeTodayOverview(
                isDark: false,
                loaded: true,
                todayCourseCount: 4,
                todoDone: 1,
                todoTotal: 5,
                nextExam: null,
                onCourses: () => picks.add(0),
                onTodos: () => picks.add(1),
                onExam: () => picks.add(2)),
          )),
          scale: 1.6));
      for (final label in ['查看该周课表', '查看当天待办', '查看考试安排']) {
        final target = find.byTooltip(label);
        expect(target, findsOneWidget, reason: style.id);
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await tester.pump();
      }
      expect(picks, [0, 1, 2], reason: style.id);
      expect(tester.takeException(), isNull, reason: style.id);
    }
  });

  testWidgets('三套新增底栏在自定义顺序下只触发点中的页', (tester) async {
    size(tester, 320);
    const pages = [NavPage.course, NavPage.home, NavPage.user];
    final picks = <NavPage>[];
    for (final style in [
      AppDesignStyle.bisqueDrip,
      AppDesignStyle.stubClub,
      AppDesignStyle.lilacBento,
    ]) {
      picks.clear();
      AppTheme.setDesignStyle(style);
      final bar = switch (style) {
        AppDesignStyle.bisqueDrip => BisqueDripDock(
            visible: pages, current: pages.first, onSelect: picks.add),
        AppDesignStyle.stubClub => StubClubDock(
            visible: pages, current: pages.first, onSelect: picks.add),
        _ => LilacBentoDock(
            visible: pages, current: pages.first, onSelect: picks.add),
      };
      await tester
          .pumpWidget(app(Scaffold(bottomNavigationBar: bar), scale: 1.6));
      for (final page in pages) {
        await tester.tap(find.bySemanticsLabel(S.t('nav_${page.id}')));
        await tester.pump();
      }
      expect(picks, pages, reason: style.id);
      expect(tester.takeException(), isNull, reason: style.id);
    }
  });

  testWidgets('磁吸导航被系统取消不会切页，轻触展开后能选择页面', (tester) async {
    size(tester, 320);
    final picks = <NavPage>[];
    await tester.pumpWidget(app(Scaffold(
        body: EdgeMagneticNavIsland(
            visible: NavPage.values,
            current: NavPage.values.first,
            enableIdleBreathing: false,
            onSelect: picks.add))));
    const handle = Offset(315, 385);
    final gesture = await tester.startGesture(handle);
    await gesture.moveTo(const Offset(302, 470));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(picks, isEmpty);
    await tester.tapAt(handle);
    await tester.pumpAndSettle();
    expect(picks, isEmpty);
    await tester.tapAt(const Offset(265, 490));
    await tester.pumpAndSettle();
    expect(picks, [NavPage.values.last]);
    await tester.dragFrom(handle, const Offset(-210, 0));
    await tester.pumpAndSettle();
    expect(picks, [NavPage.values.last]);
    await tester.tapAt(const Offset(160, 101));
    await tester.pumpAndSettle();
    expect(picks, [NavPage.values.last, NavPage.values.first]);
  });

  testWidgets('外观页窄屏大字切换不丢自选色，恢复时同步清除风格', (tester) async {
    size(tester, 320);
    const custom = Color(0xff346786);
    AppTheme.setPrimary(custom);
    await tester.pumpWidget(ValueListenableBuilder(
        valueListenable: AppTheme.styleNotifier,
        builder: (_, __, ___) => app(const DisplaySettingsPage(), scale: 1.6)));
    await tester.pump();
    for (final id in [
      'native',
      'stompbox-gig',
      'even-keel',
      'bisque-drip',
      'stub-club',
      'lilac-bento',
      'classic',
      'native'
    ]) {
      final tile = find.byKey(ValueKey('style-$id'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(AppTheme.designStyle.id, id);
      expect(AppTheme.primaryNotifier.value, custom);
      expect(await StorageService.loadDesignStyle(), id);
      if (id == 'native') {
        for (final finish in [
          NativeFinish.glass,
          NativeFinish.chrome,
          NativeFinish.glass
        ]) {
          final tile = find.text(finish.label);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(AppTheme.nativeFinish, finish);
          expect(await StorageService.loadNativeFinish(), finish.id);
        }
      }
      expect(tester.takeException(), isNull);
    }
    expect(find.text('主题色'), findsNothing);
    final restore = find.text('恢复默认外观');
    await tester.scrollUntilVisible(restore, 240,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复').last);
    await tester.pumpAndSettle();
    expect(AppTheme.nativeFinish, NativeFinish.chrome);
    expect(await StorageService.loadNativeFinish(), 'chrome');
    expect(AppTheme.designStyle, AppDesignStyle.classic);
    expect(await StorageService.loadDesignStyle(), 'classic');
    expect(AppTheme.primaryNotifier.value, AppTheme.defaultPrimary);
  });

  for (final style in AppDesignStyle.values) {
    for (final dark in [false, true]) {
      testWidgets('${style.id} dark=$dark 小屏大字、课表背景、1/2/3 节及概览',
          (tester) async {
        size(tester, 320);
        AppTheme.setMode(dark ? ThemeMode.dark : ThemeMode.light);
        AppTheme.setDesignStyle(style);
        for (var bg = 0; bg < 4; bg++) {
          CourseStorage.backgroundColorCache =
              bg == 1 || bg == 2 ? 0xffb9c8dc : null;
          CourseStorage.bgGradientCache = bg == 2;
          CourseStorage.backgroundImageCache =
              bg == 3 ? 'assets/images/app_icon.png' : '';
          await tester.pumpWidget(app(
            Scaffold(
              body: StyleAtmosphereBackdrop(
                child: ListView(children: [
                  HomeWeekStrip(selected: DateTime.now(), onSelected: (_) {}),
                  HomeTodayOverview(
                    isDark: dark,
                    loaded: true,
                    todayCourseCount: 12,
                    todoDone: 15,
                    todoTotal: 15,
                    nextExam: null,
                  ),
                  CourseStylePreview(
                    week: 1,
                    todayWeekday: 2,
                    monday: DateTime(2026, 9, 7),
                    courses: [
                      for (var i = 1; i <= 3; i++)
                        Course(
                            id: 'c$i',
                            weekday: i,
                            startSlot: 1,
                            endSlot: i,
                            name: '电机与拖动基础',
                            classroom: '信控楼 302',
                            weeks: '1-16周',
                            colorValue: 0xffb2cbfe),
                    ],
                  ),
                ]),
              ),
              bottomNavigationBar: style == AppDesignStyle.native
                  ? LiquidGlassTabBar(
                      visible: NavPage.values,
                      current: NavPage.home,
                      onSelect: (_) {})
                  : null,
            ),
            scale: 1.8,
          ));
          await tester.pump(const Duration(milliseconds: 320));
          expect(tester.takeException(), isNull, reason: 'background=$bg');
        }
      });
    }
  }
}
