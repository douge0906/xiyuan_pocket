import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/web_update_notice.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    AppLocale.current = AppLanguage.zh;
    AppTheme.setDesignStyle(AppDesignStyle.classic);
  });

  Future<BuildContext> mount(WidgetTester tester, {bool dark = false}) async {
    await tester.pumpWidget(MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      home: const Scaffold(body: Text('home')),
    ));
    return tester.element(find.text('home'));
  }

  testWidgets('已有用户首次打开显示一次，关闭后仍可在设置中回看', (tester) async {
    SharedPreferences.setMockInitialValues({'web_update_seen_2026-12-14-2': true});
    final context = await mount(tester);
    final first = WebUpdateNotice.onStartup(context, returning: true);
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.text('网页版已更新'), findsOneWidget);
    expect(find.textContaining('无需安装'), findsOneWidget);
    expect(find.textContaining('锡小鹿'), findsOneWidget);
    expect(find.text('界面全面焕新'), findsOneWidget);
    expect(find.textContaining('Stompbox Gig'), findsOneWidget);
    expect(find.text('3D 校园地图优化'), findsOneWidget);
    expect(find.text('新增「一键教评」入口'), findsOneWidget);
    expect(find.textContaining('在学校网页填写并提交'), findsOneWidget);
    expect(find.textContaining('自动续期'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await first;
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    WebUpdateNotice.show(context);
    WebUpdateNotice.show(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('刚通过引导的用户不再弹出本期说明', (tester) async {
    final context = await mount(tester);
    await WebUpdateNotice.onStartup(context, returning: false);
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('不盖住其它页面，返回关闭后同版不重弹', (tester) async {
    final context = await mount(tester);
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('next'))));
    await tester.pumpAndSettle();
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    WebUpdateNotice.onStartup(context, returning: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  for (final style in AppDesignStyle.values) {
    testWidgets('小屏大字可滚动到末尾并关闭 · ${style.name}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      AppTheme.setDesignStyle(style);
      for (final dark in [false, true]) {
        AppLocale.current = dark ? AppLanguage.en : AppLanguage.zh;
        final context = await mount(tester, dark: dark);
        WebUpdateNotice.show(context);
        await tester.pumpAndSettle();
        final last = find.text(dark ? 'Fixes and improvements' : '修复多项问题');
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
