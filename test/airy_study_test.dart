import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/study_models.dart';
import 'package:xiyuan_pocket/pages/tools/my_study_page.dart';
import 'package:xiyuan_pocket/providers/user_config_provider.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/study_store.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

class _ExampleUser extends UserConfigNotifier {
  @override
  UserConfig build() => const UserConfig(username: 'example');
}

StudyCourse _course(String name, String no, StudyState state,
        {bool server = true}) =>
    StudyCourse(
      courseNo: no,
      name: name,
      credits: 3.5,
      nature: '必修',
      category: '专业基础',
      hours: '讲课 32 学时',
      state: state,
      stateFromServer: server,
      suggestYear: '2026',
      score: state == StudyState.passed ? '92' : '',
    );

final _study = StudyArchive(
  mode: StudyMode.full,
  major: '示例专业',
  gpa: 3.62,
  totalCourses: 135,
  passedCourses: 17,
  studyingCourses: 15,
  requiredCredits: 165,
  earnedCredits: 40.5,
  fetchedAt: DateTime(2026, 12, 15, 12, 30),
  blocks: [
    StudyBlock(
        id: 'one',
        name: '专业基础',
        passedDoors: 2,
        earnedCredits: 7,
        courses: [
          _course('电力电子技术与新能源控制系统实验', 'EL-101', StudyState.studying),
          _course('模拟电子技术基础', 'EL-102', StudyState.passed),
          _course('电路分析', 'EL-103', StudyState.replaced),
          _course('自动控制原理', 'EL-104', StudyState.notStarted),
        ]),
    StudyBlock(id: 'two', name: '专业方向', courses: [
      _course('工业控制网络', 'PR-201', StudyState.studying),
      _course('现代电机控制', 'PR-202', StudyState.failed),
    ]),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  int requests = 0;
  setUp(() {
    requests = 0;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });
  Future<void> show(WidgetTester t,
      {StudyArchive? cached,
      StudyArchive? response,
      bool small = false,
      bool dark = false,
      bool local = false}) async {
    if (local) {
      const course = Course(
          id: 'one',
          name: '本机示例课',
          weekday: 2,
          startSlot: 3,
          endSlot: 4,
          classroom: '示例教室',
          colorValue: 0xff6644ee);
      SharedPreferences.setMockInitialValues({
        'course_table_courses': jsonEncode([course.toJson(), course.toJson()])
      });
    }
    if (cached != null) expect(await StudyStore.save(cached), isTrue);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(small ? 320 : 390, small ? 710 : 1320);
    t.view.padding = const FakeViewPadding(bottom: 48);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetPadding);
    await t.pumpWidget(ProviderScope(
        overrides: [
          userConfigProvider.overrideWith(_ExampleUser.new),
          studyApiProvider.overrideWithValue((
              {String username = '',
              String password = '',
              required String xnm,
              required String xqm}) async {
            requests++;
            if (response == null) throw Exception('教务连接中断');
            return {'data': response};
          }),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                  textScaler: small
                      ? const TextScaler.linear(1.4)
                      : MediaQuery.textScalerOf(ctx)),
              child: child!),
          home: const MyStudyPage(),
        )));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(requests, cached == null ? 1 : 0);
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    if (target.evaluate().isEmpty) {
      await t.scrollUntilVisible(target, 180,
          scrollable: find.byType(Scrollable).first, maxScrolls: 8);
    }
    await t.ensureVisible(target.first);
    await t.pumpAndSettle();
    await t.tap(target.first);
    await t.pumpAndSettle();
  }

  test('按课程名、课号和状态查找，保留原始板块与学分', () {
    expect(_study.filtered({}, keyword: '  '), same(_study.blocks));
    expect(
        _study
            .filtered({StudyState.studying}, keyword: '  pr-2 ')
            .single
            .courses
            .single
            .name,
        '工业控制网络');
    expect(_study.filtered({StudyState.studying}, keyword: '自动'), isEmpty);
    expect(_study.blocks.first.courseCount, 4);
    expect(_study.blocks.first.progress, .5);
    expect(_study.earnedCredits, 40.5);
  });

  testWidgets('命中的课程自动展开，学分、通过数和筛选数量分别按各自范围显示', (t) async {
    await show(t, cached: _study);
    expect(t.getBottomLeft(find.byType(ListView).first).dy, 1272);
    expect(
        t.widget<CampusDeer>(find.byType(CampusDeer)).scene, CampusScene.study);
    expect(find.text('已获 40.5 / 要求 165 学分'), findsOneWidget);
    expect(find.text('计划  135', findRichText: true), findsOneWidget);
    expect(find.text('在 6 门明细中搜课名或课号'), findsOneWidget);
    await tap(t, find.text('在读 2'));
    expect(find.text('匹配 2 / 6 门'), findsOneWidget);
    expect(find.text('匹配 1 / 4 门'), findsOneWidget);
    expect(find.text('整个板块通过 2 / 4 门'), findsOneWidget);
    expect(find.text('工业控制网络'), findsOneWidget);
    expect(find.text('电路分析'), findsNothing);
    await tap(t, find.text('专业方向'));
    expect(find.text('工业控制网络'), findsNothing);
    await t.enterText(find.byType(TextField), 'PR-201');
    await t.pumpAndSettle();
    expect(find.text('工业控制网络'), findsOneWidget);
    expect(find.text('匹配 1 / 6 门'), findsOneWidget);
    await t.enterText(find.byType(TextField), '模拟');
    await t.pumpAndSettle();
    expect(find.text('当前筛选下没有课程'), findsOneWidget);
    expect(find.text('已获 40.5 / 要求 165 学分'), findsOneWidget);
    await tap(t, find.text('重置筛选'));
    expect(find.text('电路分析'), findsOneWidget);
    expect(find.text('工业控制网络'), findsNothing);
    expect(find.text('完成 50%'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets('课程详情中的成绩与建议学期保留，换账号时弹窗和列表都不再显示原数据', (t) async {
    await show(t, cached: _study, dark: true);
    expect(find.text('92'), findsNothing);
    await tap(t, find.text('模拟电子技术基础'));
    expect(find.text('92'), findsOneWidget);
    expect(find.text('EL-102'), findsOneWidget);
    expect(find.text('建议学期'), findsOneWidget);
    StorageService.accountRevision.value++;
    await t.pumpAndSettle();
    expect(find.text('账号已切换，请重新打开页面'), findsOneWidget);
    expect(find.text('92'), findsNothing);
    expect(find.text('EL-102'), findsNothing);
    expect(find.text('示例专业'), findsNothing);
  });

  testWidgets('详情打开时跟随系统字号重排，滚动读完成绩再恢复原字号', (t) async {
    await show(t, cached: _study);
    await tap(t, find.text('模拟电子技术基础'));
    t.view.physicalSize = const Size(360, 640);
    await t.pumpAndSettle();
    final label = find.text('课程号');
    final code = find.text('EL-102');
    final close = find.byType(CloseButton);
    expect(
        t.getTopLeft(code).dx, greaterThanOrEqualTo(t.getTopRight(label).dx));
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    await t.pumpAndSettle();
    expect(
        t.getTopLeft(code).dy, greaterThanOrEqualTo(t.getBottomLeft(label).dy));
    expect(t.getTopLeft(code).dx, t.getTopLeft(label).dx);
    final closeAt = t.getCenter(close);
    await t.ensureVisible(find.text('92'));
    await t.pumpAndSettle();
    expect(t.getCenter(close), closeAt);
    expect(t.getBottomLeft(find.text('92')).dy, lessThan(640 - 48));
    t.platformDispatcher.textScaleFactorTestValue = 1;
    await t.pumpAndSettle();
    expect(
        t.getTopLeft(code).dx, greaterThanOrEqualTo(t.getTopRight(label).dx));
    await tap(t, close);
    expect(code, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('网络失败时显示本机课表并区分尚未查到和明确未配置', (t) async {
    await show(t, local: true);
    expect(find.text('教务连接中断'), findsOneWidget);
    expect(find.text('本机示例课'), findsOneWidget);
    expect(find.text('教务暂未配置培养方案'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('上次成功'), findsNothing);
  });

  testWidgets('有培养方案缺失标记时仅供参考，不编造通过率', (t) async {
    await show(t, local: true, cached: StudyArchive.unconfigured());
    expect(find.text('本机示例课'), findsOneWidget);
    expect(find.textContaining('教务暂未配置培养方案'), findsOneWidget);
    expect(find.textContaining('无法据此判断'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('教务仅提供课表时没有虚构的计划和未修统计', (t) async {
    final a = StudyArchive(mode: StudyMode.degraded, blocks: [
      StudyBlock(
          id: 'D',
          name: '基础',
          courses: [_course('大学物理', 'A17', StudyState.studying, server: false)])
    ]);
    await show(t, cached: a, dark: true);
    expect(find.text('仅课表'), findsOneWidget);
    expect(find.textContaining('课表推导'), findsOneWidget);
    expect(find.textContaining('通过'), findsNothing);
    expect(find.text('未修'), findsNothing);
    await tap(t, find.text('大学物理'));
    expect(find.textContaining('客户端推导'), findsOneWidget);
  });

  testWidgets('刷新失败保留已有档案，并标出缓存的获取时间', (t) async {
    await show(t, cached: _study);
    expect(find.text('本地缓存 · 12-15 12:30'), findsOneWidget);
    await tap(t, find.byTooltip('重新获取学业数据'));
    expect(find.byType(SnackBar), findsNothing);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.textContaining('上次成功'), findsOneWidget);
    expect(find.text('示例专业'), findsOneWidget);
    expect((await StudyStore.load())?.earnedCredits, 40.5);
    expect(requests, 1);
  });

  testWidgets('滚离页头后手动刷新失败会显示提醒，保留浏览位置', (t) async {
    await show(t, cached: _study, small: true);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(150);
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('重新获取学业数据'));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('教务连接中断'), findsOneWidget);
    expect(scroll.position.pixels, greaterThan(100));
  });

  testWidgets('首次只获得部分档案时不标成历史记录，也不写入完整缓存', (t) async {
    await show(t,
        response: StudyArchive(
            mode: StudyMode.full,
            partial: true,
            blocks: [_study.blocks.first],
            earnedCredits: 9));
    expect(find.text('部分板块未能刷新，请稍后重试'), findsOneWidget);
    expect(find.textContaining('上次成功'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(await StudyStore.load(), isNull);
  });

  for (final trial in [true, false]) {
    testWidgets('320 大字英文总览与课程详情可达，轻盈紫 $trial', (t) async {
      AppTheme.setAiryClassic(trial);
      await AppLocale.setLanguage(AppLanguage.en);
      await show(t, cached: _study, small: true);
      expect(find.byType(CampusDeer), trial ? findsOneWidget : findsNothing);
      expect(find.byType(TextField), trial ? findsOneWidget : findsNothing);
      await tap(t, find.text('电力电子技术与新能源控制系统实验'));
      expect(find.text('EL-101'), findsOneWidget);
      await tap(t, find.byType(CloseButton));
      expect(find.text('EL-101'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
