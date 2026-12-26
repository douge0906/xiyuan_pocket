import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/balance_detail_pages.dart';
import 'package:xiyuan_pocket/pages/tools/campus_map_page.dart';
import 'package:xiyuan_pocket/services/campus/campus_store.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/tool_navigator.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

class _Routes extends NavigatorObserver {
  Route<dynamic>? last;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    last = route;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'user_username': 'demo', 'user_remember_password': false});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final (style, finish) in [
    for (final style in AppDesignStyle.values) (style, NativeFinish.chrome),
    (AppDesignStyle.native, NativeFinish.glass)
  ]) {
    testWidgets(
        '服务基线 · ${style.id} ${finish.id} · 目录完整、无重复，按真实分发路径检查目标页，不启动外部操作',
        (tester) async {
      addTearDown(() {
        AppTheme.setDesignStyle(AppDesignStyle.classic);
        AppTheme.setNativeFinish(NativeFinish.chrome);
      });
      AppTheme.setNativeFinish(finish);
      AppTheme.setDesignStyle(style);
      const targets = {
        'grade_push': 'GradeQueryPage',
        'exam_query': 'ExamQueryPage',
        'empty_classroom': 'EmptyClassroomPage',
        'my_study': 'MyStudyPage',
        'student_evaluation': 'EvaluationHubPage',
        'xyl_calendar': 'XylCalendarPage',
        'library': 'ResourceCenterPage',
        'textbook': 'TextbookPage',
        'campus_map': 'CampusMapPage',
        'student_handbook': 'HandbookPage',
        'notebook': 'NotebookPage',
        'gomoku': 'GomokuPage',
        'doudizhu': 'DoudizhuPage',
        'chaoxing_sync': 'ChaoxingSyncPage',
        'cprint_scan': 'CprintPage',
        'cainiao_pickup': 'CainiaoPage',
        'principal_mailbox': 'PrincipalMailboxPage',
      };
      expect(
          mainServices.map((item) => item.id), unorderedEquals(targets.keys));
      final routes = _Routes();
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          navigatorObservers: [routes],
          home: const Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      for (final entry in {
        ...targets,
        'countdown': 'CountdownPage',
        'timetable_library': 'TimetableSearchPage'
      }.entries) {
        routes.last = null;
        final opened = ToolNavigator.open(context, entry.key);
        await tester.idle();
        final route = routes.last;
        expect(route, isA<MaterialPageRoute>(), reason: entry.key);
        final page = (route as MaterialPageRoute).builder(context);
        expect(page.runtimeType.toString(), entry.value, reason: entry.key);
        routes.navigator!.pop();
        await opened;
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('校内会话不会拼接不同账号的数据，排队清除覆盖旧写入', () async {
    await CampusStore.saveSession({'mock': 'a'}, username: 'demo');
    expect(await CampusStore.loadFreshSession(username: 'demo'), {'mock': 'a'});
    expect(await CampusStore.loadFreshSession(username: 'other'), isNull);
    await Future.wait([
      CampusStore.saveSession({'mock': 'b'}, username: 'other'),
      CampusStore.clearSession(),
    ]);
    expect(await CampusStore.loadFreshSession(username: 'other'), isNull);
  });

  test('从教室传入楼栋和房间，拒绝多楼混合、座位号及未知地点', () {
    expect(CampusMapPage.classroomTarget('思贤 - 301 室'), '思贤楼301');
    expect(CampusMapPage.classroomTarget('勤学楼 205教室'), '勤学楼205');
    expect(CampusMapPage.classroomTarget('思源楼201、尚诚楼202'), isNull);
    expect(CampusMapPage.classroomTarget('思源楼 201 / 202'), '思源楼');
    expect(CampusMapPage.classroomTarget('线上考试'), isNull);
    expect(File('assets/images/app_icon.png').lengthSync(), greaterThan(0));
  });

  testWidgets('一卡通本地记录先于网络探测显示', (t) async {
    final gate = Completer<void>();
    DormService.debugEnsureNetworkFresh = () => gate.future;
    addTearDown(() {
      DormService.debugEnsureNetworkFresh = null;
      if (!gate.isCompleted) gate.complete();
    });
    await DormService.saveTurnoverCache(const CardTurnoverPage(items: [
      CardTxn(
          time: '2026-12-01 10:00:00',
          title: '离线测试',
          place: '食堂',
          amountYuan: 2,
          isIncome: false,
          balanceYuan: 8),
    ], total: 1, current: 1, pages: 1));
    await t.pumpWidget(const MaterialApp(home: CardBalancePage(balance: 8)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('离线测试'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    gate.complete();
    await t.pump();
  });
}
