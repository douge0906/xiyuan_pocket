import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/daily_updates.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/daily_updates_card.dart';

const dorm = DormInfo(
    feeitemid: 1, buildingValue: 'test', buildingName: '测试', room: '101');

Future<void> account(String id) =>
    StorageService.saveUserConfig(UserConfig(username: id));
Future<void> grades(List<String> scores, {String? owner}) =>
    StorageService.saveGradeCache({
      'semesters': [
        {
          'name': '测试学期',
          'courses': [
            for (final score in scores) {'kcmc': '同名课程', 'cj': score},
          ]
        },
      ],
    }, expectedOwner: owner);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({'user_username': 'demoA'});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('成绩首次同步、同名课乱序和数值格式不提示，新增和改分保留 48 小时', () async {
    await grades(['80', '85', '']);
    await grades(['85', '80.0', '']);
    expect((await StorageService.loadGradeCache())!['grade_notice'], isNull);
    await grades(['90', '85', '合格']);
    await grades(['85', '合格', '90']);
    final cache = await StorageService.loadGradeCache();
    final notice = GradeNotice.recent(cache, DateTime.now())!;
    expect(notice.count, 2);
    expect(GradeNotice.recent(cache, notice.at.add(const Duration(hours: 48))),
        isNull);
  });

  test('不跨充值预测，样本不足、过期、零消耗不误报', () {
    final now = DateTime(2026, 12, 15);
    ElectricityPoint p(int ago, double balance) =>
        (time: now.subtract(Duration(hours: ago)), balance: balance, kwh: null);
    ElectricityEstimate? calc(List<ElectricityPoint> points) =>
        ElectricityEstimate.from(points, now);
    expect(calc([p(49, 2)]), isNull);
    expect(calc([p(0, 10)])!.low, isTrue);
    expect(calc([p(50, 20), p(0, 10)])!.days, isNull);
    expect(calc([p(48, 11), p(24, 11), p(0, 11)])!.days, isNull);
    expect(calc([p(48, 19), p(24, 11), p(0, 14)])!.days, isNull);
    expect(calc([p(48, 14), p(24, 12), p(0, 10)])!.days, 5);
  });

  test('短时间重复查询合并，但保留充值分界', () async {
    for (final balance in [7.0, 6.0, 16.0, 15.0]) {
      await DormService.saveElecPoint(balance, dorm: dorm);
    }
    final points = await DormService.loadElecPoints(dorm: dorm);
    expect(points.map((p) => p.balance), [6, 15]);
  });

  test('宿舍、电费、一卡通、流水、成绩与迟到响应按账号隔离', () async {
    final owner = await StorageService.gradeOwner();
    await DormStore.save(dorm);
    await DormService.saveElecPoint(8, dorm: dorm);
    await DormService.saveCardCache(12);
    await DormService.saveTurnoverCache(const CardTurnoverPage(items: [
      CardTxn(
          time: '12:00',
          title: 'demo',
          place: 'A',
          amountYuan: 1,
          balanceYuan: null,
          isIncome: false)
    ], total: 1, current: 1, pages: 1));
    await account('demoB');
    await grades(['90'], owner: owner);
    expect(await StorageService.loadGradeCache(), isNull);
    expect(await DormStore.load(), isNull);
    expect(await DormService.loadElecPoints(dorm: dorm), isEmpty);
    expect(await DormService.loadCardCache(), isNull);
    expect(await StorageService.loadCardBalanceCache(), isNull);
    expect(await DormService.loadTurnoverCache(), isNull);
    await account('demoA');
    expect((await DormStore.load())!.room, '101');
    expect((await DormService.loadElecPoints(dorm: dorm)).single.balance, 8);
    expect(await DormService.loadCardCache(), 12);
    expect(await DormService.loadTurnoverCache(), isNotNull);
  });

  testWidgets('320 宽大字深浅色四套风格，点击锡小鹿显示本机提醒，换号立即清空', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    addTearDown(() => AppTheme.setDesignStyle(AppDesignStyle.classic));
    await grades(['80']);
    await grades(['88']);
    await DormStore.save(dorm);
    await DormService.saveElecPoint(8, dorm: dorm);
    await ExamStorage.saveExams([
      {
        'name': '测试课程',
        'date': DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .split('T')
            .first,
        'classroom': '思源楼301',
        'start_time': '09:00'
      }
    ]);
    for (final style in AppDesignStyle.values) {
      AppTheme.setDesignStyle(style);
      for (final dark in [false, true]) {
        await t.pumpWidget(MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.5)),
              child: child!),
          home: const Scaffold(
              body: Column(children: [
            DeerShortcut(),
            Expanded(child: SingleChildScrollView(child: DailyUpdatesCard()))
          ])),
        ));
        await t.pumpAndSettle();
        expect(find.textContaining('明天 · 测试课程'), findsOneWidget);
        expect(find.textContaining('1 门成绩'), findsOneWidget);
        expect(find.textContaining('电费余额偏低'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    }
    await t.tap(find.byType(DeerShortcut));
    await t.pumpAndSettle();
    expect(find.text('今日提醒'), findsOneWidget);
    await account('demoB');
    await t.pumpAndSettle();
    expect(find.textContaining('测试课程'), findsNothing);
    expect(find.textContaining('电费余额偏低'), findsNothing);
    expect(find.text('暂时没有新提醒'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byType(DeerShortcut), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
