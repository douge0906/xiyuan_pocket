import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/app.dart' show MainApp;
import 'package:xiyuan_pocket/main.dart' show XiYuanToolboxApp;
import 'package:xiyuan_pocket/pages/onboarding_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/legal_consent.dart';
import 'package:xiyuan_pocket/services/nav_prefs.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/services/onboarding_prefs.dart';

/// 快速开始七步：能不能走完、模式选完有没有真落盘、没勾同意时不能过。
///
/// 这几个点都必须有测试：它们是「首次启动」的唯一路径，
/// 一旦哪一步不动，新装的人就卡在门口 —— 而老用户永远看不到。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // NavPrefs 是进程级 notifier：上一个用例改过的布局会漏到下一个用例，
    // 必须显式回出厂，否则「点眼睛能不能隐藏」这种断言全看执行顺序。
    await NavPrefs.reset();
    // AppLocale 也是进程级静态状态：语言页的用例切到英文后要还原，
    // 否则后面的用例找不到中文文案。
    AppLocale.current = AppLanguage.zh;
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    addTearDown(() => AppTheme.setDesignStyle(AppDesignStyle.classic));
  });

  /// 点一下再走两帧：翻页用的是 420ms 动画，只 pump 一次长时长
  /// 只能把第一帧推到终点，动画控制器要到下一帧才真正开始计时。
  ///
  /// 1100ms 是给最后一步留的：点完「同意并去登录」会先停 980ms 播收尾动画
  /// 再 pop，pump 不够就会留下 pending timer，测试直接判失败。
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
  }

  Future<void> pumpOnboarding(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: const OnboardingPage(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('开屏定位只在点击后单独授权，拒绝后可去设置或跳过', (tester) async {
    const channel = MethodChannel('wxxy/campus_location');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'settings') return true;
      return call.method == 'request' ? 'blocked' : 'denied';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await pumpOnboarding(tester);
    for (final title in ['开始设置', '继续', '就这个', '继续', '继续']) {
      await tapText(tester, title);
    }
    await tester.pumpAndSettle();
    List<Offset> titlePositions() => [
          for (final title in ['通知', '位置信息', '触感反馈'])
            tester.getTopLeft(find.text(title)),
        ];
    final before = titlePositions();
    expect(before.map((p) => p.dx).toSet(), hasLength(1));
    expect(
        before[2].dy - before[1].dy, closeTo(before[1].dy - before[0].dy, .1));
    expect(calls, ['status']);
    final button = find.byType(Switch).at(1);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(calls, ['status', 'request']);
    expect(find.text('点此前往设置授权'), findsOneWidget);
    expect(titlePositions(), before);
    await tester.tap(find.text('位置信息'));
    await tester.pumpAndSettle();
    expect(calls, ['status', 'request', 'settings']);
    await tapText(tester, '继续');
    expect(find.text('我已阅读并同意'), findsOneWidget);
  });

  testWidgets('七步能走完，选极简模式会真正隐藏三页', (tester) async {
    await pumpOnboarding(tester);
    expect(find.text('开始设置'), findsOneWidget);

    await tapText(tester, '开始设置');
    // 第二步：五个标签的介绍
    expect(find.text('五大功能，统一锡院'), findsOneWidget);

    await tapText(tester, '继续');
    // 第三步：两张模式卡片
    expect(find.text('默认模式'), findsOneWidget);
    expect(find.text('极简模式'), findsOneWidget);

    await tapText(tester, '极简模式');
    await tapText(tester, '就这个');
    expect(find.text('选一种界面风格'), findsOneWidget);
    await tapText(tester, '继续');

    // 第五步：语言（不点也继续）
    expect(find.text('用什么语言？'), findsOneWidget);
    await tapText(tester, '继续');

    // 第六步：可选权限（不点也继续）
    expect(find.text('按需开启权限'), findsOneWidget);
    expect(find.text('位置信息'), findsOneWidget);
    await tapText(tester, '继续');

    // 第七步：同意
    expect(find.text('我已阅读并同意'), findsOneWidget);
    await tapText(tester, '我已阅读并同意');
    await tapText(tester, '同意并去登录');
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Text &&
            widget.data == '掌上锡院' &&
            widget.style?.decoration == TextDecoration.none),
        findsOneWidget);

    // 模式落进 NavPrefs：只剩课表（「我的」是固定页，永远可见、不参与隐藏）
    expect(NavPrefs.visible, {NavPage.course, NavPage.user});
    expect(await OnboardingPrefs.isDone(), isTrue);
    expect(await OnboardingPrefs.mode(), OnboardingMode.minimal);
    expect(await LegalConsentService.isAccepted(), isTrue);

    // 收尾动画 1250ms，先让计时器走完。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1250));
    await tester.pump(const Duration(milliseconds: 400));

    // 让周期定时器随页面销毁
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('应用切换语言保留主页面和首次引导路由', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: XiYuanToolboxApp()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final main = find.byType(MainApp, skipOffstage: false);
    final state = tester.state(main);
    await tapText(tester, '开始设置');
    await tapText(tester, '继续');
    await tapText(tester, '就这个');
    expect(find.text('选一种界面风格'), findsOneWidget);
    await tapText(tester, 'Native 原生');
    expect(await StorageService.loadDesignStyle(), 'native');
    expect(tester.state(main), same(state));
    await tapText(tester, '继续');
    await tester.tap(find.text('English').first);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.state(main), same(state));
    expect(find.byType(OnboardingPage, skipOffstage: false), findsOneWidget);
    expect(find.text('Which language?'), findsOneWidget);
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'I have read and agree to');
    await tapText(tester, 'Agree and sign in');
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(await OnboardingPrefs.isDone(), isTrue);
    expect(find.byType(OnboardingPage, skipOffstage: false), findsNothing);
    expect(tester.state(main), same(state));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('语言页点选立即生效并留在本页，点继续才翻页', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '开始设置');
    await tapText(tester, '继续');
    await tapText(tester, '就这个');
    expect(find.text('选一种界面风格'), findsOneWidget);
    await tapText(tester, '继续');
    expect(find.text('用什么语言？'), findsOneWidget);

    // 点 English：本页立刻变英文（这就是预览），但不能自动翻页。
    await tester.tap(find.text('English').first);
    await tester.pump();
    expect(find.text('Which language?'), findsOneWidget);
    expect(find.text('Optional permissions'), findsNothing);
    // 切换遮罩约 420ms 后消失；等它走完，避免留下未完成的计时器。
    await tester.pump(const Duration(milliseconds: 450));

    // 只有点「Continue」才进入下一步。
    await tapText(tester, 'Continue');
    expect(find.text('Optional permissions'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('第二步点标签只看介绍，「调整」态下点才是收起', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '开始设置');

    // 平时点标签只是切介绍，不会把它关掉。
    final tab = find.byKey(const ValueKey<String>('bar-message'));
    expect(tab, findsOneWidget);

    await tester.tap(tab);
    await tester.pump(const Duration(milliseconds: 300));
    expect(NavPrefs.layout.hidden.contains(NavPage.message), isFalse);

    // 进「调整」态再点，才是收起。
    await tester.tap(find.text('调整'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tab);
    await tester.pump(const Duration(milliseconds: 300));

    expect(NavPrefs.layout.hidden.contains(NavPage.message), isTrue);
    // 模拟导航条上也真的没了
    expect(NavPrefs.visible.contains(NavPage.message), isFalse);

    // 再点一次放回来
    await tester.tap(tab);
    await tester.pump(const Duration(milliseconds: 300));
    expect(NavPrefs.layout.hidden.contains(NavPage.message), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('跳过介绍仍选模式，风格跨页保留，跳过后仍需同意', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '跳过');
    await tapText(tester, '就这个');
    await tapText(tester, 'Native 原生');
    await tapText(tester, '继续');
    await tapText(tester, '上一步');
    expect(find.text('选一种界面风格'), findsOneWidget);
    expect(await StorageService.loadDesignStyle(), 'native');
    await tapText(tester, '跳过');
    expect(find.text('同意并去登录'), findsOneWidget);
    expect(await LegalConsentService.isAccepted(), isFalse);
    expect(await OnboardingPrefs.isDone(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('没勾同意时点「同意并去登录」不前进，什么都不写', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '开始设置');
    await tapText(tester, '继续');
    await tapText(tester, '就这个');
    expect(find.text('选一种界面风格'), findsOneWidget);
    await tapText(tester, '继续');
    await tapText(tester, '继续');
    await tapText(tester, '继续');

    await tapText(tester, '同意并去登录');

    // 还停在第七步，且什么都没写
    expect(find.text('同意并去登录'), findsOneWidget);
    expect(await OnboardingPrefs.isDone(), isFalse);
    expect(await LegalConsentService.isAccepted(), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('默认模式 = 四页都显示', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '开始设置');
    await tapText(tester, '继续');
    await tapText(tester, '就这个');
    expect(find.text('选一种界面风格'), findsOneWidget);
    await tapText(tester, '继续');
    await tapText(tester, '继续');
    await tapText(tester, '继续');
    await tapText(tester, '我已阅读并同意');
    await tapText(tester, '同意并去登录');

    expect(NavPrefs.visible, {
      NavPage.home,
      NavPage.message,
      NavPage.course,
      NavPage.service,
      NavPage.user,
    });
    expect(await OnboardingPrefs.mode(), OnboardingMode.full);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1250));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('第三步可选择侧边磁吸灵动条并在完成后持久化生效', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, '开始设置');
    await tapText(tester, '继续');

    expect(find.text('导航栏形态'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('onboarding-nav-bottom')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('onboarding-nav-edge')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('onboarding-nav-edge')));
    await tester.pump(const Duration(milliseconds: 300));
    // 未完成引导前不提前写盘
    expect(NavPrefs.mode, NavBarMode.bottomBar);

    await tapText(tester, '就这个');
    await tapText(tester, '上一步');
    // 往返步骤保留选择状态
    await tapText(tester, '就这个');
    await tapText(tester, '继续');
    await tapText(tester, '继续');
    await tapText(tester, '继续');
    await tapText(tester, '我已阅读并同意');
    await tapText(tester, '同意并去登录');

    expect(NavPrefs.mode, NavBarMode.edgeMagneticIsland);
    expect(NavPrefs.useEdgeMagneticIsland, isTrue);

    // 模拟冷启动重读确认持久化
    NavPrefs.modeNotifier.value = NavBarMode.bottomBar;
    await NavPrefs.ensureLoaded();
    expect(NavPrefs.mode, NavBarMode.edgeMagneticIsland);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1250));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏大字下模式与导航栏形态选择页零溢出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 690);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const OnboardingPage(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await tapText(tester, '跳过');

    expect(find.text('导航栏形态'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('onboarding-nav-edge')),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
