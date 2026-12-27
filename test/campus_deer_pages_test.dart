import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/balance_detail_pages.dart';
import 'package:xiyuan_pocket/pages/tools/grade_query_page.dart';
import 'package:xiyuan_pocket/pages/user/user_cards.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'user_username': 'fixture-user'});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> showPage(WidgetTester t, Widget page) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 1400);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: page,
    )));
    await t.pumpAndSettle();
    expect(MediaQuery.sizeOf(t.element(find.byType(Scaffold).last)).width, 320);
    expect(t.takeException(), isNull);
  }

  testWidgets('英文大字下展开按钮另起一行，给加权和学分留出空间', (t) async {
    final previous = AppLocale.current;
    addTearDown(() => AppLocale.setLanguage(previous));
    await AppLocale.setLanguage(AppLanguage.en);
    await StorageService.saveGradeCache({
      'semesters': [
        {
          'name': '2025-2026-1',
          'courses': [
            {'kcmc': 'Fixture', 'xf': 2, 'jd': 4, 'cj': '90', 'kcxzmc': '必修'},
          ],
        },
      ],
    });
    await showPage(t, const GradeQueryPage());
    expect(t.getTopLeft(find.text('All / Electives')).dy,
        greaterThan(t.getBottomLeft(find.text('Required credits')).dy));
  });

  testWidgets('个人信息开关同时遮住姓名、学号和宿舍，恢复后宿舍仍可编辑', (t) async {
    var taps = 0;
    await showPage(
        t,
        Scaffold(
            body: UserInfoCard(
          name: '示例同学',
          studentId: 'DEMO-STUDENT',
          dormText: '示例楼 101',
          onDormTap: () => taps++,
        )));
    expect(t.widget<CampusDeer>(find.byType(CampusDeer)).scene,
        CampusScene.profile);
    await t.tap(find.byTooltip('隐藏个人信息'));
    await t.pumpAndSettle();
    for (final value in ['示例同学', 'DEMO-STUDENT', '示例楼 101']) {
      expect(find.text(value, skipOffstage: false), findsNothing);
    }
    await t.tap(find.byTooltip('显示个人信息'));
    await t.pumpAndSettle();
    expect(find.text('示例同学'), findsOneWidget);
    expect(find.text('DEMO-STUDENT'), findsOneWidget);
    await t.tap(find.text('示例楼 101'));
    expect(taps, 1);
  });

  testWidgets('总览保留必修口径，切换同一学年的两个学期后只列出所选课程', (t) async {
    await StorageService.saveGradeCache({
      'semesters': [
        for (final term in [1, 2])
          {
            'name': '2025-2026-$term',
            'courses': [
              {
                'kcmc': '示例课程 $term',
                'xf': 2,
                'jd': 4,
                'cj': '90',
                'kcxzmc': term == 1 ? '必修' : '选修'
              },
            ]
          },
      ],
    });
    await showPage(t, const GradeQueryPage());
    expect(find.text('必修课绩点'), findsOneWidget);
    expect(find.text('25-26-1'), findsOneWidget);
    expect(find.text('25-26-2'), findsOneWidget);
    await t.tap(find.text('全部 / 选修'));
    await t.pumpAndSettle();
    expect(find.text('选修'), findsOneWidget);
    await t.tap(find.text('收起'));
    await t.pumpAndSettle();
    await t.tap(find.text('全部学期'));
    await t.pumpAndSettle();
    t
        .widget<CupertinoPicker>(find.byType(CupertinoPicker))
        .scrollController!
        .jumpToItem(1);
    await t.pumpAndSettle();
    await t.tap(find.text('确定'));
    await t.pumpAndSettle();
    expect(find.text('示例课程 2'), findsOneWidget);
    expect(find.text('示例课程 1'), findsNothing);
    expect(find.text('必修课绩点'), findsOneWidget);
  });

  testWidgets('缓存刷新失败明确提示，隐藏余额时移除趋势图和流水，保留付款提醒', (t) async {
    final today = DateUtils.dateOnly(DateTime.now());
    await DormService.saveTurnoverCache(CardTurnoverPage(
      items: [
        for (final day in [0, 1])
          CardTxn(
              time: today.subtract(Duration(days: day)).toString(),
              title: '示例消费',
              place: '测试食堂',
              amountYuan: 2.35,
              isIncome: false,
              balanceYuan: 11.25),
      ],
      total: 2,
      current: 1,
      pages: 1,
    ));
    DormService.debugEnsureNetworkFresh = () async {};
    DormService.debugTurnoverFetcher =
        ({int page = 1, int size = 20, String type = ''}) async => null;
    addTearDown(() {
      DormService.debugEnsureNetworkFresh = null;
      DormService.debugTurnoverFetcher = null;
    });
    await showPage(t, const CardBalancePage(balance: 11.25));
    expect(find.text('交易明细刷新失败，当前显示上次记录'), findsOneWidget);
    expect(find.textContaining('共 ¥4.70'), findsOneWidget);
    expect(find.text('示例消费'), findsNWidgets(2));
    await t.tap(find.byTooltip('隐藏余额和交易明细'));
    await t.pumpAndSettle();
    for (final value in ['11.25', '2.35', '4.70', '示例消费', '消费趋势']) {
      expect(find.textContaining(value, skipOffstage: false), findsNothing);
    }
    expect(find.textContaining('请勿重复充值'), findsOneWidget);
    await t.tap(find.byTooltip('显示余额和交易明细'));
    await t.pumpAndSettle();
    expect(find.text('¥ 11.25'), findsOneWidget);
    expect(find.text('示例消费'), findsNWidgets(2));
  });
}
