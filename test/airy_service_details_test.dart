import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/balance_detail_pages.dart';
import 'package:xiyuan_pocket/pages/tools/grade_query_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/elec_unit.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/balance_cards.dart';
import 'package:xiyuan_pocket/widgets/card_spending_chart.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'user_username': 'fixture-user'});
    FlutterSecureStorage.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() => AppTheme.setAiryClassic(false));

  Future<void> show(WidgetTester t, Widget page, {bool dark = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 1380);
    t.view.padding = const FakeViewPadding(bottom: 48);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx)
            .copyWith(textScaler: const TextScaler.linear(1.4)),
        child: child!,
      ),
      home: page,
    )));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    if (page is GradeQueryPage ||
        page is CardBalancePage ||
        page is ElectricityPage) {
      expect(t.getBottomLeft(find.byType(ListView).first).dy, 1380 - 48,
          reason: '内容应避开三键导航区');
    }
  }

  testWidgets('成绩搜索仅改变命中列表，标出总览和学期统计范围', (t) async {
    await StorageService.saveGradeCache({
      'semesters': [
        {
          'name': '2026-2027-1',
          'courses': [
            for (final n in [1, 2, 3, 4])
              {
                'kcmc': '示例课程 $n',
                'jsxm': '教师 $n',
                'xf': 2,
                'jd': n == 4 ? 3 : 4,
                'cj': n == 4 ? '80' : '90',
                'kcxzmc': n == 4 ? '选修' : '必修',
              },
          ],
        },
      ],
    });
    await show(t, const GradeQueryPage());
    expect(find.text('示例课程 4'), findsNothing);
    expect(find.text('统计全部学期'), findsNothing);
    await t.tap(find.text('全部 / 选修'));
    await t.pumpAndSettle();
    expect(find.text('选修'), findsOneWidget);
    await t.enterText(find.byType(TextField), '教师 4');
    await t.pumpAndSettle();
    expect(find.text('统计全部学期'), findsOneWidget);
    expect(find.textContaining('整个学期 · 必修绩点 4.00'), findsOneWidget);
    expect(find.text('匹配 1 / 4 门'), findsOneWidget);
    expect(find.text('示例课程 4'), findsOneWidget);
    expect(find.text('示例课程 1'), findsNothing);
    expect(find.text('必修课绩点'), findsOneWidget);
    await t.tap(find.byTooltip('清除搜索'));
    await t.pumpAndSettle();
    expect(find.text('统计全部学期'), findsNothing);
    expect(find.text('示例课程 1'), findsOneWidget);
  });

  final today = DateUtils.dateOnly(DateTime.now());
  String date(int offset) {
    final day = today.subtract(Duration(days: offset));
    return '${day.month}/${day.day}';
  }

  CardTxn txn(int offset, double value, {bool income = false}) => CardTxn(
        time: today.subtract(Duration(days: offset)).toString(),
        title: income ? '测试充值' : '示例消费',
        place: '测试食堂',
        amountYuan: value,
        isIncome: income,
        balanceYuan: 20.5,
      );

  testWidgets('趋势图选中一天只合计支出，切换隐私后移除数字和选择状态', (t) async {
    DormService.debugEnsureNetworkFresh = () async {};
    DormService.debugTurnoverFetcher = (
            {int page = 1, int size = 20, String type = ''}) async =>
        CardTurnoverPage(
          items: [
            txn(0, 1.2),
            txn(0, 2.35),
            txn(0, 20, income: true),
            txn(2, 4.6)
          ],
          current: 1,
          total: 4,
          pages: 1,
        );
    addTearDown(() {
      DormService.debugEnsureNetworkFresh = null;
      DormService.debugTurnoverFetcher = null;
    });
    await show(t, const CardBalancePage(balance: 20.5), dark: true);
    expect(find.textContaining('共 ¥8.15'), findsOneWidget);
    await t.tap(find.text(date(1)));
    await t.pumpAndSettle();
    expect(find.text('${date(1)} 支出 ¥0.00'), findsOneWidget);
    await t.tap(find.text(date(0)));
    await t.pumpAndSettle();
    expect(find.text('${date(0)} 支出 ¥3.55'), findsOneWidget);
    await t.tap(find.byTooltip('隐藏余额和交易明细'));
    await t.pumpAndSettle();
    expect(find.byType(CardSpendingChart, skipOffstage: false), findsNothing);
    expect(find.textContaining('3.55', skipOffstage: false), findsNothing);
    expect(find.textContaining('请勿重复充值'), findsOneWidget);
    await t.tap(find.byTooltip('显示余额和交易明细'));
    await t.pumpAndSettle();
    expect(find.textContaining('点按查看每日支出'), findsOneWidget);
  });

  testWidgets('未加载完的日期不能显示支出为零，再点当天恢复峰值', (t) async {
    await show(
        t,
        Scaffold(
            body: CardSpendingChart(
          items: [txn(0, 12), txn(1, 6)],
          hasMore: true,
        )));
    await t.tap(find.text(date(6)));
    await t.pumpAndSettle();
    expect(find.text('${date(6)} 流水未加载完整'), findsOneWidget);
    await t.tap(find.text(date(0)));
    await t.pumpAndSettle();
    expect(find.text('${date(0)} 已加载支出 ¥12.00'), findsOneWidget);
    await t.tap(find.text(date(0)));
    await t.pumpAndSettle();
    expect(find.textContaining('峰值 ¥12.00'), findsOneWidget);
  });

  const dorm = DormInfo(
      feeitemid: 1, buildingValue: 'demo', buildingName: '示例公寓', room: '302');
  const onlyMoney = ElectricityInfo(
      text: '示例', balance: 49.3, kwh: null, buildingName: '示例公寓', room: '302');

  testWidgets('偏好度数但宿舍只提供金额，服务卡与详情均保留金额', (t) async {
    await ElecUnitStore.set(ElecUnit.kwh);
    addTearDown(() => ElecUnitStore.set(ElecUnit.yuan));
    await show(
        t,
        Scaffold(
            body: UserBalanceCards(
          isDark: false,
          cardBalance: 11.25,
          balanceLoading: false,
          balanceRefreshing: false,
          balanceError: null,
          campusOnline: true,
          probed: true,
          elec: onlyMoney,
          elecLoading: false,
          elecError: null,
          dorm: dorm,
          onRefreshCard: () {},
          onDetailCard: () {},
          onElecTap: () {},
        )));
    expect(find.textContaining('-- 度'), findsNothing);
    expect(find.textContaining('49.30', findRichText: true), findsOneWidget);
    await show(t, const ElectricityPage(info: onlyMoney, dorm: dorm),
        dark: true);
    expect(find.text('49.30 元'), findsOneWidget);
    expect(find.text('该片区仅提供金额'), findsOneWidget);
    expect(t.widget<CampusDeer>(find.byType(CampusDeer)).scene,
        CampusScene.electricity);
    expect(ElecUnitStore.unit.value, ElecUnit.kwh);
    expect(find.textContaining('请勿重复缴费'), findsOneWidget);
  });

  testWidgets('英文大字、切换电费单位和多条记录可以共存', (t) async {
    final initial = AppLocale.current;
    addTearDown(() => AppLocale.setLanguage(initial));
    await AppLocale.setLanguage(AppLanguage.en);
    await ElecUnitStore.set(ElecUnit.yuan);
    addTearDown(() => ElecUnitStore.set(ElecUnit.yuan));
    // 连续上升的余额模拟充值，存储层会保留每次的记录。
    for (int i = 0; i < 11; i++) {
      await DormService.saveElecPoint(26.8 + i, kwh: 52.5 + i, dorm: dorm);
    }
    await show(
        t,
        const ElectricityPage(
          info: ElectricityInfo(
              text: '示例',
              balance: 36.8,
              kwh: 62.5,
              buildingName: '示例公寓',
              room: '302'),
          dorm: dorm,
        ));
    expect(find.text('36.80 CNY'), findsOneWidget);
    expect(find.text('Last 11 records'), findsOneWidget);
    await t.tap(find.text('Show units'));
    await t.pumpAndSettle();
    expect(find.text('62.50 kWh'), findsWidgets);
    expect(find.text('About ¥ 36.80'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
