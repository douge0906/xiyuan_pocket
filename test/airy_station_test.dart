import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/tools/cainiao_page.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_store.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'user_username': 'fixture-user'});
    FlutterSecureStorage.setMockInitialValues({});
    await CainiaoStore.clear();
    AppTheme.setAiryClassic(true);
  });
  tearDown(() => AppTheme.setAiryClassic(false));

  Future<void> show(WidgetTester t,
      {bool dark = false, double scale = 1.4}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 690);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(MaterialApp(
      theme: (dark ? AppTheme.darkTheme : AppTheme.lightTheme)
          .copyWith(platform: TargetPlatform.android),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const CainiaoPage(),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('小屏键盘上方可提交和关闭，空表单留在本机校验', (t) async {
    await http.runWithClient(() async {
      await show(t);
      expect(find.text('小鹿陪你取快递'), findsOneWidget);
      await t.tap(find.text('用淘宝账号登录'));
      await t.pumpAndSettle();
      await t.tap(find.text('继续登录'));
      await t.pumpAndSettle();
      expect(find.text('短信登录淘宝，仅读取本人的包裹和身份码。'), findsOneWidget);
      await t.tap(find.byType(TextField).first);
      t.view.viewInsets = const FakeViewPadding(bottom: 288);
      await t.pumpAndSettle();
      final action = find.text('登录');
      expect(action.hitTestable(), findsOneWidget);
      expect(t.getBottomLeft(action).dy, lessThanOrEqualTo(402));
      expect(find.byTooltip('收起键盘'), findsOneWidget);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(find.text('请输入 11 位手机号'), findsOneWidget);
      await t.tap(find.byTooltip('关闭'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.text('用淘宝账号登录'), findsOneWidget);
      expect(t.takeException(), isNull);
    }, () => MockClient((_) async => fail('空表单不应请求短信或登录')));
  });

  for (final language in AppLanguage.values) {
    testWidgets('320 双倍字号的驿站入口无需翻到介绍末尾 · ${language.name}', (t) async {
      await AppLocale.setLanguage(language);
      addTearDown(() => AppLocale.setLanguage(AppLanguage.zh));
      await http.runWithClient(() async {
        await show(t, scale: 2);
        final action = find.text(S.tr('用淘宝账号登录'));
        expect(action.hitTestable(), findsOneWidget);
        expect(t.getBottomLeft(action).dy, lessThanOrEqualTo(690 - 48));
        expect(t.getTopLeft(action).dy,
            lessThan(t.getTopLeft(find.text(S.tr('按驿站取件'))).dy));
        await t.tap(action);
        await t.pumpAndSettle();
        expect(find.text(S.tr('继续登录')), findsOneWidget);
        expect(t.takeException(), isNull);
      }, () => MockClient((_) async => fail('展示说明不应发起请求')));
    });

    testWidgets('驿站横屏或分屏时先显示完整登录按钮 · ${language.name}', (t) async {
      await AppLocale.setLanguage(language);
      addTearDown(() => AppLocale.setLanguage(AppLanguage.zh));
      await http.runWithClient(() async {
        await show(t, scale: 2);
        t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
        addTearDown(t.view.resetPadding);
        for (final size in const [
          Size(740, 360),
          Size(568, 320),
          Size(320, 360),
          Size(390, 480),
          Size(740, 360),
        ]) {
          t.view.physicalSize = size;
          await t.pumpAndSettle();
          final action = find.widgetWithText(FilledButton, S.tr('用淘宝账号登录'));
          expect(action.hitTestable(), findsOneWidget, reason: '$size');
          expect(
              t.getBottomLeft(action).dy, lessThanOrEqualTo(size.height - 48),
              reason: '$size');
          final security = find.text(S.tr('登录态仅保存在本机'));
          expect(security.hitTestable(), findsOneWidget, reason: '$size');
          expect(
              t.getBottomLeft(security).dy, lessThanOrEqualTo(size.height - 48),
              reason: '$size');
          expect(find.byType(DeerArt), findsOneWidget);
          expect(t.takeException(), isNull);
        }
        await t.tap(find.text(S.tr('用淘宝账号登录')));
        await t.pumpAndSettle();
        expect(find.text(S.tr('继续登录')).hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }, () => MockClient((_) async => fail('查看说明无需联网')));
    });
  }

  testWidgets('长运单与已取操作不重叠，清除搜索及撤销后恢复包裹', (t) async {
    await CainiaoStore.saveCookies({'demo': 'fixture'});
    const waybill = 'DEMO-000000123456789000-ABC-2345';
    const station = {
      'stationMessageDTO': {
        'stationName': '示例校园驿站',
        'stationId': 'mock',
        'stationAddress': '校园生活区',
      },
      'packageList': [
        {
          'waybillNo': waybill,
          'status': '3',
          'pickupCode': 'AB-030-565415',
          'upCpCode': 'ZTO',
        },
      ],
    };
    await http.runWithClient(() async {
      await show(t, dark: true);
      expect(find.text('待取 1 件'), findsOneWidget);
      expect(find.byTooltip('复制运单号'), findsOneWidget);
      expect(t.getBottomRight(find.text(waybill)).dy,
          lessThanOrEqualTo(t.getTopRight(find.text('标记已取')).dy));
      await t.enterText(find.byType(TextField), '不存在');
      await t.pumpAndSettle();
      expect(find.text('没有匹配的包裹'), findsOneWidget);
      expect(t.widgetList<DeerArt>(find.byType(DeerArt)).map((d) => d.variant),
          contains(EmptyArtVariant.search));
      await t.tap(find.byTooltip('清除'));
      await t.pumpAndSettle();
      expect(find.text('AB-030-565415'), findsOneWidget);
      await t.ensureVisible(find.text('标记已取'));
      await t.tap(find.text('标记已取'));
      await t.pumpAndSettle();
      expect(find.text('包裹都取完啦'), findsOneWidget);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(find.text(waybill), findsOneWidget);
      expect(t.takeException(), isNull);
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({
              'ret': ['SUCCESS'],
              'data': {
                'data': {
                  'stationPackageAssembleList': [station]
                }
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'})));
  });
}
