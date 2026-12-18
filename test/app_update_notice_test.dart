import 'dart:io';

import 'package:xiyuan_pocket/services/app_update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/app_update_notice.dart';

void main() {
  test('正式版、内测版和当前版本的更新判定，公告与包版本一致', () {
    const version = AppUpdateNotice.version;
    expect(File('pubspec.yaml').readAsLinesSync(),
        contains('version: $version+88'));
    for (final old in ['1.1.0', '1.1.0+74', '1.1.0+86']) {
      expect(AppUpdateService.compareVersions(version, old), greaterThan(0));
    }
    expect(AppUpdateService.compareVersions('v1.2.0', version), 0);
    expect(AppUpdateService.compareVersions('1.1.0', version), lessThan(0));
    expect(
        AppUpdateService.compareVersions('1.2.0', '1.2.0-rc1'), greaterThan(0));
  });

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
    SharedPreferences.setMockInitialValues(
        {'app_update_seen_2026-12-17-2': true});
    final context = await mount(tester);
    final first = AppUpdateNotice.onStartup(context);
    AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.text('更新公告'), findsOneWidget);
    expect(find.textContaining('1.2.0'), findsOneWidget);
    expect(find.textContaining('Native 可选两种材质'), findsOneWidget);
    expect(find.textContaining('单次调课'), findsOneWidget);
    expect(find.text('更多的功能'), findsOneWidget);
    expect(find.text('新增一键教评、五子棋等服务。'), findsOneWidget);
    expect(find.textContaining('锡小鹿'), findsNothing);
    expect(find.textContaining('每日消息'), findsNothing);
    expect(find.textContaining('学分显示'), findsOneWidget);
    expect(find.text('三维校园地图'), findsOneWidget);
    expect(find.textContaining('不开定位也能手动选点'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await first;
    AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    AppUpdateNotice.show(context);
    AppUpdateNotice.show(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('全新安装和覆盖安装均只显示一次', (tester) async {
    final context = await mount(tester);
    final first = AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await first;
    AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('不盖住其它页面，返回关闭后同版不重弹', (tester) async {
    final context = await mount(tester);
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('next'))));
    await tester.pumpAndSettle();
    AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    AppUpdateNotice.onStartup(context);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    AppUpdateNotice.onStartup(context);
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
        AppUpdateNotice.show(context);
        await tester.pumpAndSettle();
        expect(find.text(dark ? 'More features' : '更多的功能'), findsOneWidget);
        expect(find.textContaining(dark ? 'Gomoku' : '五子棋'), findsOneWidget);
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
