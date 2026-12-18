import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/contributors_page.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/pages/sponsors_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/ui_prefs.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UiPrefs.motion = 0;
  });
  tearDown(() {
    UiPrefs.motion = 1;
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppLocale.current = AppLanguage.zh;
  });

  testWidgets('无需登录可搜索赞赏入口，查看、放大本地原图不会联网', (tester) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      final primary = ValueNotifier(Colors.purple);
      addTearDown(primary.dispose);
      await tester.pumpWidget(MaterialApp(
        home: SettingsPage(
          signedIn: false,
          onLogout: ({bool wipe = false}) async {},
          themeMode: ThemeMode.light,
          onThemeChanged: (_) async {},
          primaryColor: primary,
          onPrimaryChanged: (_) async {},
        ),
      ));
      await tester.pumpAndSettle();
      for (final query in ['赞助者名单', '微信赞赏码', '打赏']) {
        await tester.enterText(find.byType(TextField).first, query);
        await tester.pumpAndSettle();
        expect(find.text('赞助与致谢'), findsOneWidget);
      }
      await tester.tap(find.text('赞助与致谢'));
      await tester.pumpAndSettle();
      expect(find.byType(SponsorsPage), findsOneWidget);
      expect(find.text('赞助者'), findsOneWidget);
      expect(find.text('暂无公开署名'), findsOneWidget);
      expect(find.text('放大赞赏码'), findsNothing);
      await tester.scrollUntilVisible(find.text('赞助一下'), 100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('赞助一下'));
      await tester.pumpAndSettle();
      expect(find.text('支持掌上锡院'), findsOneWidget);
      expect(find.text('感谢你的喜欢'), findsOneWidget);
      expect(find.text('赞助将用于'), findsOneWidget);
      expect(find.text('赞助者名单'), findsNothing);
      expect(find.textContaining('默认匿名'), findsOneWidget);
      expect(find.text('是否赞助均不影响任何功能。'), findsOneWidget);
      await tester.ensureVisible(find.text('放大赞赏码'));
      await tester.pumpAndSettle();
      expect((await rootBundle.load(SponsorsPage.image)).lengthInBytes,
          greaterThan(0));
      await tester.tap(find.text('放大赞赏码'));
      await tester.pumpAndSettle();
      final viewer =
          tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.transformationController!.value.getMaxScaleOnAxis(),
          greaterThan(1));
      final picture = tester.widget<Image>(find.descendant(
          of: find.byType(InteractiveViewer), matching: find.byType(Image)));
      expect((picture.image as AssetImage).assetName, SponsorsPage.image);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('赞助一下').hitTestable(), findsOneWidget);
      expect(requests.single.url.path, '/api/v1/sponsors');
    },
        () => MockClient((r) async {
              requests.add(r);
              return http.Response('{}', 404);
            }));
  });

  testWidgets('名单独立匿名获取，兼容未上线、重试、撤下名单与部分错误字段', (tester) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: SponsorsPage()));
      await tester.pumpAndSettle();
      expect(find.text('暂时无法读取赞助者名单'), findsOneWidget);
      expect(find.text(Contributor.defaults.first.name), findsNothing);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('公开昵称'), findsOneWidget);
      expect(find.text('公开备注'), findsOneWidget);
      expect(find.text('只显示名字'), findsOneWidget);
      expect(find.textContaining('1888'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -90));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MaterialApp(home: SponsorsPage()));
      await tester.pumpAndSettle();
      expect(find.text('赞助一下'), findsOneWidget);
      expect(find.text('暂无公开署名'), findsOneWidget);
      expect(find.text('公开昵称'), findsNothing);
      expect(requests.length, 3);
      for (final request in requests) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/sponsors');
        expect(request.url.query, isEmpty);
        expect(request.headers.containsKey('authorization'), isFalse);
      }
    },
        () => MockClient((r) async {
              requests.add(r);
              if (requests.length == 1) return http.Response('{}', 503);
              return http.Response.bytes(
                  utf8.encode(jsonEncode({
                    'items': requests.length == 2
                        ? [
                            null,
                            {},
                            {'name': 0},
                            {'name': ' '},
                            {'name': ' 公开昵称 ', 'note': '公开备注', 'amount': 1888},
                            {'name': '只显示名字', 'note': false},
                          ]
                        : [],
                  })),
                  200);
            }));
  });

  testWidgets('空名单也自动滚动，拖动暂停，末尾能直接打开赞助页', (tester) async {
    UiPrefs.motion = 1;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: SponsorsPage()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final controller =
          tester.widget<ListView>(find.byType(ListView)).controller!;
      expect(controller.offset, greaterThan(0));
      await tester.drag(find.byType(ListView), const Offset(0, -45));
      await tester.pump();
      final paused = controller.offset;
      await tester.pump(const Duration(seconds: 2));
      expect(controller.offset, paused);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(paused));
      expect(find.text('赞助一下').hitTestable(), findsOneWidget);
      await tester.tap(find.text('赞助一下'));
      await tester.pumpAndSettle();
      expect(find.byType(SupportPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, 0);
    }, () => MockClient((r) async => http.Response('{"items":[]}', 200)));
  });

  testWidgets('七套风格在小屏、大字、中英文和暗色下能从致谢页查看赞赏码', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.reset);
    for (final style in AppDesignStyle.values) {
      AppTheme.setDesignStyle(style);
      for (final dark in [false, true]) {
        AppLocale.current = dark ? AppLanguage.en : AppLanguage.zh;
        await http.runWithClient(() async {
          await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            themeAnimationDuration: Duration.zero,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(dark ? 1.65 : 1.3),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const SponsorsPage(),
          ));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(find.text(S.tr('赞助一下')), 90);
          await tester.pumpAndSettle();
          await tester.tap(find.text(S.tr('赞助一下')));
          await tester.pumpAndSettle();
          expect(find.byType(SupportPage), findsOneWidget,
              reason: '$style / dark=$dark');
          await tester.ensureVisible(find.text(S.tr('放大赞赏码')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(S.tr('放大赞赏码')));
          await tester.pumpAndSettle();
          expect(find.byType(InteractiveViewer), findsOneWidget);
          await tester.tap(find.byType(CloseButton));
          await tester.pumpAndSettle();
          expect(find.text(S.tr('自愿支持')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }, () => MockClient((r) async => http.Response('{"items":[]}', 200)));
      }
    }
  });
}
