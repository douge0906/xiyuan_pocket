import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/tools/empty_classroom_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/campus/empty_classroom_fetcher.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

const _rooms = [
  {
    'building': '勤学楼',
    'name': 'A101',
    'code': 'A101',
    'seats': 60,
    'examSeats': 30
  },
  {'building': '勤学楼', 'name': 'A102', 'code': 'A-102', 'seats': 40},
  {'building': '', 'buildingCode': '笃学楼', 'name': 'B202', 'examSeats': 100},
  {'building': '笃学楼', 'name': 'B203', 'seats': 80},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int optionCalls = 0, queryCalls = 0;
  String? building;
  List<int>? pickedSlots;
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'guide_seen_feature_classroom': true});
    FlutterSecureStorage.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
    optionCalls = queryCalls = 0;
    building = null;
    pickedSlots = null;
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> show(WidgetTester t,
      {bool dark = false,
      bool small = false,
      double? scale,
      Future<Map<String, dynamic>> Function()? result}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(small ? 320 : 390, 1250);
    t.view.padding = const FakeViewPadding(bottom: 48);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetPadding);
    final api = (
      options: ({bool forceRefresh = false}) async {
        optionCalls++;
        return <String, dynamic>{
          'data': const EmptyClassroomOptions(
            xnm: '2026',
            xqm: '3',
            campusId: 'main',
            campusLabel: '主校区',
            weekMax: 19,
            buildings: [
              EmptyClassroomBuilding(value: '', label: '全部'),
              EmptyClassroomBuilding(value: 'B', label: '笃学楼')
            ],
            sections: [
              EmptyClassroomSection(
                  index: 1, period: '上午', time: '08:00-08:45'),
              EmptyClassroomSection(
                  index: 2, period: '上午', time: '08:55-09:40'),
              EmptyClassroomSection(
                  index: 3, period: '上午', time: '10:10-10:55'),
              EmptyClassroomSection(
                  index: 4, period: '上午', time: '11:05-11:50'),
              EmptyClassroomSection(index: 6, period: '下午', time: '14:40-15:25')
            ],
          ).toJson()
        };
      },
      query: (
          {required List<int> weeks,
          required List<int> weekdays,
          required List<int> slots,
          required String buildingValue,
          EmptyClassroomOptions? options}) async {
        queryCalls++;
        building = buildingValue;
        pickedSlots = slots;
        if (result != null) return await result();
        return <String, dynamic>{
          'data': {
            'total': buildingValue.isEmpty ? 20 : 2,
            'rooms': buildingValue.isEmpty ? _rooms : _rooms.skip(2).toList()
          }
        };
      },
    );
    await t.pumpWidget(ProviderScope(
        overrides: [classroomApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale ?? (small ? 1.4 : 1))),
              child: child!),
          home: const EmptyClassroomPage(),
        )));
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.byType(ListView).first).dy, 1202);
    expect(optionCalls, 0);
    expect(queryCalls, 0);
  }

  Future<void> tap(WidgetTester t, Finder item) async {
    await t.ensureVisible(item.first);
    await t.pumpAndSettle();
    await t.tap(item.first);
    await t.pumpAndSettle();
  }

  Future<void> prepare(WidgetTester t) async {
    await tap(t, find.text(S.tr('节次')));
    await tap(t, find.textContaining('08:00-08:45'));
    await tap(t, find.text(S.tr('确定')));
  }

  Future<void> query(WidgetTester t) async {
    await prepare(t);
    await tap(t, find.text(S.tr('查询空教室')));
    expect(queryCalls, 1);
    expect(pickedSlots, [1]);
    expect(building, '');
  }

  testWidgets('只查已载入的房间，座位下限含等号，考试座不代替普通座', (t) async {
    await show(t);
    expect(t.widget<CampusDeer>(find.byType(CampusDeer)).scene,
        CampusScene.classroom);
    await query(t);
    expect(find.textContaining('教务共 20 间'), findsOneWidget);
    expect(find.text('A101'), findsOneWidget);
    expect(find.textContaining('A101 ·'), findsNothing);
    expect(find.byTooltip('地图查看'), findsNWidgets(2));
    await tap(t, find.text('≥ 40 座'));
    expect(find.text('匹配 3 / 4 间'), findsOneWidget);
    expect(find.text('A102'), findsOneWidget);
    expect(find.text('B202'), findsNothing);
    await t.enterText(find.byType(TextField), ' 勤学 a-10 ');
    await t.pumpAndSettle();
    expect(find.text('匹配 1 / 4 间'), findsOneWidget);
    expect(find.text('A102'), findsOneWidget);
    await tap(t, find.text('≥ 80 座'));
    expect(find.text('已载入的教室中没有匹配项'), findsOneWidget);
    expect(find.text('这个时段没有空闲教室'), findsNothing);
    await tap(t, find.byTooltip('清除搜索'));
    expect(find.text('B203'), findsOneWidget);
    expect(find.text('B202'), findsNothing);
    await tap(t, find.text('重置筛选'));
    expect(find.text('B202'), findsOneWidget);
    expect(optionCalls, 1);
    expect(queryCalls, 1);
  });

  testWidgets('常用楼优先，未改条件直接返回，确认修改后旧结果与筛选失效', (t) async {
    await show(t, dark: true);
    await query(t);
    await tap(t, find.byTooltip('设为常用，结果优先显示').last);
    expect(t.getTopLeft(find.text('B203')).dy,
        lessThan(t.getTopLeft(find.text('A101')).dy));
    await tap(t, find.text('≥ 80 座'));
    await tap(t, find.text('修改条件'));
    await tap(t, find.text('返回结果'));
    expect(find.text('匹配 1 / 4 间'), findsOneWidget);
    await tap(t, find.text('修改条件'));
    await tap(t, find.text('楼号'));
    await tap(t,
        find.descendant(of: find.byType(Dialog), matching: find.text('笃学楼')));
    expect(find.text('返回结果'), findsNothing);
    expect(find.text('B203'), findsNothing);
    await tap(t, find.text('查询空教室'));
    expect(building, 'B');
    expect(queryCalls, 2);
    expect(find.text('B202'), findsOneWidget);
    expect(find.textContaining('匹配 1 /'), findsNothing);
  });

  testWidgets('更换账号后，旧查询返回不能显示旧结果', (t) async {
    final pending = Completer<Map<String, dynamic>>();
    await show(t, result: () => pending.future);
    await prepare(t);
    await t.tap(find.text('查询空教室'));
    await t.pump();
    expect(queryCalls, 1);
    StorageService.accountRevision.value++;
    pending.complete({
      'data': {'rooms': _rooms, 'total': 4}
    });
    await t.pumpAndSettle();
    expect(find.text('A101'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('大字英文选择周次、节次与空结果可重查', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    await show(t,
        small: true,
        result: () async => {
              'data': {'rooms': [], 'total': 0}
            });
    await tap(t, find.text(S.tr('周次')));
    await tap(t, find.byTooltip(S.tr('关闭')));
    await query(t);
    expect(find.text(S.tr('这个时段没有空闲教室')), findsOneWidget);
    expect(find.text(S.tr('查询空教室')), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('英文横屏给节次列表留出空间，整组选中和单独取消可交叉使用', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    await show(t, scale: 1.6);
    await tap(t, find.text(S.tr('节次')));
    t.view.physicalSize = const Size(740, 360);
    await t.pumpAndSettle();
    final first = find.textContaining('08:00-08:45');
    final all = find.textContaining('Morning');
    expect(first.hitTestable(), findsOneWidget);
    expect(all.hitTestable(), findsOneWidget);
    expect(find.textContaining('上午'), findsNothing);
    await tap(t, all);
    await tap(t, first);
    await tap(t, find.text(S.tr('确定')));
    t.view.physicalSize = const Size(390, 1250);
    await t.pumpAndSettle();
    await tap(t, find.text(S.tr('查询空教室')));
    expect(pickedSlots, [2, 3, 4]);
    expect(t.takeException(), isNull);
  });

  testWidgets('教务可选节次不连续时不提交无效节次，重新勾选后可查', (t) async {
    await show(t);
    await tap(t, find.text('节次'));
    await tap(t, find.text('13:45-14:30'));
    await tap(t, find.text('确定'));
    await tap(t, find.text('查询空教室'));
    expect(queryCalls, 0);
    expect(find.text('教务提供的周次或节次有变化，请确认后重新查询'), findsOneWidget);
    await tap(t, find.text('节次'));
    expect(find.text('13:45-14:30'), findsNothing);
    await tap(t, find.text('14:40-15:25'));
    await tap(t, find.text('确定'));
    await tap(t, find.text('查询空教室'));
    expect(pickedSlots, [6]);
    expect(queryCalls, 1);
  });

  testWidgets('320 双倍字号完整显示节次时间，关闭弹窗不提交草稿', (t) async {
    await show(t, small: true, scale: 2);
    await tap(t, find.text('节次'));
    t.view.physicalSize = const Size(320, 690);
    await t.pumpAndSettle();
    final time = find.text('08:00-08:45');
    expect(time.hitTestable(), findsOneWidget);
    expect(t.getBottomRight(time).dx, lessThan(310));
    await tap(t, time);
    await tap(t, find.byTooltip('关闭'));
    expect(find.text('请选择节次'), findsOneWidget);
    expect(queryCalls, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('横屏楼号搜索在键盘上方可用，提交搜索可收起键盘再选楼', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    await show(t, scale: 1.6);
    await tap(t, find.text(S.tr('楼号')));
    t.view.physicalSize = const Size(740, 360);
    t.view.padding = FakeViewPadding.zero;
    await t.pumpAndSettle();
    addTearDown(t.view.resetViewInsets);
    await t.enterText(find.byType(TextField), 'B');
    t.view.viewInsets = const FakeViewPadding(bottom: 199);
    await t.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.testTextInput.receiveAction(TextInputAction.search);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, find.text('笃学楼'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('笃学楼'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('只收到总数不误报为空闲教室为零', (t) async {
    await show(t,
        result: () async => {
              'data': {'total': 28, 'rooms': []}
            });
    await query(t);
    expect(find.text('教务只返回了总数，请缩小查询范围后重试'), findsOneWidget);
    expect(find.text('这个时段没有空闲教室'), findsNothing);
  });

  testWidgets('未开启试用仍使用原来的单列表单和完整结果', (t) async {
    AppTheme.setAiryClassic(false);
    await show(t);
    expect(find.byType(CampusDeer), findsNothing);
    await query(t);
    expect(find.text('共 20 间'), findsOneWidget);
    expect(find.text('楼号'), findsOneWidget);
    expect(find.text('A101'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
