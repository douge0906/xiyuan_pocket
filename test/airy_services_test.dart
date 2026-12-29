import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/toolbox_page.dart';
import 'package:xiyuan_pocket/pages/user/user_cards.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/balance_cards.dart';
import 'package:xiyuan_pocket/widgets/profile_mask_scope.dart';
import 'package:xiyuan_pocket/widgets/service_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() => AppTheme.setAiryClassic(false));

  final layout = find.byKey(const ValueKey('service-layout-toggle'));
  Iterable<ServiceEntry> entries(WidgetTester t) =>
      t.widgetList<ServiceEntry>(find.byType(ServiceEntry));

  Future<void> pump(WidgetTester t,
      {bool dark = false, double scale = 1}) async {
    await t.binding.setSurfaceSize(const Size(320, 4200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const ToolboxPage(),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('星标和长按共用收藏，分类不重复，往返保留原顺序、隐藏、余额和搜索', (t) async {
    final first = mainServices.last;
    final target = mainServices.first;
    final hidden = mainServices[1];
    await StorageService.saveServiceOrder([first.id, target.id]);
    await StorageService.saveHiddenServices([hidden.id]);
    await StorageService.saveFavoriteServices([hidden.id]);
    await pump(t);
    expect(entries(t).first.tool.id, first.id);
    expect(entries(t).every((s) => s.listMode), isTrue);
    final card = t.element(find.byType(BalanceCardsSection));
    await t.tap(find.byKey(ValueKey('favorite-${target.id}')));
    await t.pumpAndSettle();
    expect(entries(t).first.tool.id, target.id);
    expect(await StorageService.loadFavoriteServices(), [hidden.id, target.id]);
    await t.tap(layout);
    await t.pumpAndSettle();
    expect(await StorageService.loadServiceLayoutChosen(), isTrue);
    expect(await StorageService.loadServicesGrouped(), isTrue);
    expect(entries(t).every((s) => !s.listMode), isTrue);
    expect(find.text('我的收藏'), findsOneWidget);
    expect(find.text(target.name), findsOneWidget);
    expect(find.text(hidden.name), findsNothing);
    expect(t.element(find.byType(BalanceCardsSection)), same(card));
    await t.enterText(find.byType(TextField), target.id);
    await t.pumpAndSettle();
    expect(entries(t).single.favorite, isTrue);
    expect(find.byType(BalanceCardsSection), findsNothing);
    await t.tap(layout);
    await t.pumpAndSettle();
    expect(entries(t).single.tool.id, target.id);
    expect(entries(t).single.listMode, isTrue);
    await t.tap(find.byTooltip('清除搜索'));
    await t.pumpAndSettle();
    expect(t.element(find.byType(BalanceCardsSection)), same(card));
    await t.longPress(find.text(target.name));
    await t.pumpAndSettle();
    expect(entries(t).first.tool.id, first.id);
    expect(await StorageService.loadFavoriteServices(), [hidden.id]);
    expect(await StorageService.loadServicesGrouped(), isFalse);
    expect(await StorageService.loadHiddenServices(), [hidden.id]);
    expect(await StorageService.loadServiceOrder(), [first.id, target.id]);
    await t.enterText(find.byType(TextField), hidden.id);
    await t.pumpAndSettle();
    expect(entries(t), isEmpty);
    expect(find.textContaining('没有找到'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('320 宽大字，按使用次数排序、单项分组与收藏可用 dark=$dark', (t) async {
      final top = mainServices.last;
      await StorageService.saveServiceSortMode('usage');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('tool_usage_cloud', '{"${top.id}": 20}');
      await pump(t, dark: dark, scale: 1.4);
      expect(entries(t).first.tool.id, top.id);
      await t.tap(layout);
      await t.pumpAndSettle();
      await t.longPress(find.text(top.name));
      await t.pumpAndSettle();
      expect(find.text(top.name), findsOneWidget);
      expect(entries(t).first.favorite, isTrue);
      expect(entries(t).length, mainServices.length);
      await t.tap(layout);
      await t.pumpAndSettle();
      expect(entries(t).first.tool.id, top.id);
      expect(entries(t).first.favorite, isTrue);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('遮挡个人信息时电费卡同步遮挡宿舍，刷新和两张卡各自响应', (t) async {
    final mask = ValueNotifier(false);
    addTearDown(mask.dispose);
    const dorm = DormInfo(
        feeitemid: 1, buildingValue: 'demo', buildingName: '示例公寓', room: '302');
    var detail = 0, electricity = 0, refresh = 0;
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
          body: ProfileMaskScope(
              masked: mask,
              child: SizedBox(
                  width: 300,
                  child: Column(children: [
                    UserInfoCard(
                        name: '小鹿同学',
                        studentId: 'DEMO2026',
                        dormText: dorm.display,
                        onDormTap: () {}),
                    UserBalanceCards(
                      isDark: false,
                      cardBalance: 128.6,
                      balanceLoading: false,
                      balanceRefreshing: false,
                      balanceError: null,
                      campusOnline: true,
                      probed: true,
                      elec: const ElectricityInfo(
                          text: '示例',
                          balance: 36.8,
                          kwh: 62.5,
                          buildingName: '示例公寓',
                          room: '302'),
                      elecLoading: false,
                      elecError: null,
                      dorm: dorm,
                      onRefreshCard: () => refresh++,
                      onDetailCard: () => detail++,
                      onElecTap: () => electricity++,
                    ),
                  ])))),
    ));
    await t.pumpAndSettle();
    expect(find.text(dorm.display), findsNWidgets(2));
    await t.tap(find.byTooltip('隐藏个人信息'));
    await t.pumpAndSettle();
    for (final value in ['小鹿同学', 'DEMO2026', dorm.display]) {
      expect(find.text(value, skipOffstage: false), findsNothing);
    }
    await t.tap(find.byTooltip('刷新一卡通余额'));
    expect((refresh, detail, electricity), (1, 0, 0));
    await t.tap(find.text('一卡通余额'));
    await t.tap(find.text('电费余额'));
    expect((refresh, detail, electricity), (1, 1, 1));
    await t.tap(find.byTooltip('显示个人信息'));
    await t.pumpAndSettle();
    expect(find.text(dorm.display), findsNWidgets(2));
  });
}
