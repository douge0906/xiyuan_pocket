import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/tools/exam_query_page.dart';
import 'package:xiyuan_pocket/widgets/app_card.dart';
import 'package:xiyuan_pocket/widgets/entry_dialog.dart';
import 'package:xiyuan_pocket/widgets/state_views.dart';

/// 考试安排页的「不是白屏」守门测试。
///
/// 2026-12-11 修的白屏：页面正文是一个 `Stack`，唯一非定位子项是
/// `FirstUseTip`（树里恒为 0×0）。宽松约束下 `Stack` 会按最大的非定位
/// 子项定尺寸 → 整个正文收成 0×0，`ListView` 一个子项都不建，整页只有
/// 一个 AppBar。这类 bug `analyze` 查不出来，只有真的渲染一次才发现。
Map<String, dynamic> _exam(
  String name,
  String date, {
  String room = '',
  String teacher = '',
  String source = 'server',
}) =>
    {
      'id': '$source|$name|$date',
      'name': name,
      'date': date,
      'start_time': '08:00',
      'end_time': '10:00',
      'classroom': room,
      'teacher': teacher,
      'source': source,
    };

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // 没有这个 mock，userConfigProvider 的读取会卡住/抛错，_checking 永远是 true。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secure, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secure, null);
  });

  Future<void> pumpPage(
    WidgetTester tester,
    Size size,
    double scale, {
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, content) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: content!,
        ),
        home: const ExamQueryPage(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  /// 正文容器必须有真实高度，否则就是 0×0 白屏。
  void expectBodyHasSize(WidgetTester tester) {
    final list = find.byType(ListView);
    expect(list, findsOneWidget);
    final size = tester.getSize(list);
    expect(size.width, greaterThan(0));
    expect(size.height, greaterThan(0));
  }

  for (final size in const [Size(320, 640), Size(390, 844)]) {
    for (final scale in const [1.0, 1.35]) {
      testWidgets('空数据不白屏 ${size.width}x${size.height} x$scale',
          (tester) async {
        await pumpPage(tester, size, scale);
        expect(tester.takeException(), isNull);
        expectBodyHasSize(tester);
        // 空态是「有出路的空态」，不是空白。
        expect(find.byType(EmptyState), findsOneWidget);
        expect(find.text('还没有查询结果，点右上角刷新开始查询'), findsOneWidget);
      });
    }
  }

  for (final scale in [1.0, 1.35]) {
    testWidgets('手动和同步考试等高，删除入口保留 x$scale', (tester) async {
      final day = _date(DateTime.now().add(const Duration(days: 2)));
      SharedPreferences.setMockInitialValues({
        'guide_seen_exam_manual': true,
        'exam_cache_list': jsonEncode([
          _exam('同步科目', day, room: 'B101', teacher: '教师'),
          _exam('自添科目', day, source: 'manual', room: 'B101'),
        ]),
      });
      await pumpPage(tester, const Size(320, 760), scale);
      expect(find.text('2 场考试时间冲突'), findsOneWidget);
      Size cardSize(String name) => tester.getSize(find
          .ancestor(of: find.text(name), matching: find.byType(AppCard))
          .first);
      expect(cardSize('自添科目'), cardSize('同步科目'));
      expect(find.byTooltip('删除此考试').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('有缓存数据时能渲染出每一场考试（含已完成/补考/手动）', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'exam_cache_list': jsonEncode([
        _exam('高等数学', _date(now.add(const Duration(days: 7))),
            room: '无锡学院笃学楼 A 座 305 教室（东区最里面那间）', teacher: '张三'),
        // 已结束的考试仍显示科目和「已完成」。
        _exam('大学物理（补考）', '2000-01-06', room: 'B101'),
        _exam('概率统计', _date(now.add(const Duration(days: 2))),
            source: 'manual'),
      ]),
      'exam_cache_semester': '2025-2026 第 1 学期',
      'exam_cache_updated_at': '2026-01-02T10:00:00.000',
    });
    // 最窄屏 + 最大字体：长教室名曾经把这一行顶爆。
    await pumpPage(tester, const Size(320, 740), 1.35);
    expect(tester.takeException(), isNull);
    expectBodyHasSize(tester);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('大学物理（补考）'), findsOneWidget);
    expect(find.text('概率统计'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('手动'), findsOneWidget);
    expect(find.text('2025-2026 第 1 学期'), findsOneWidget);
    expect(find.text('2 天后开考'), findsOneWidget);
    expect(find.text('1/3 场已结束'), findsOneWidget);
  });

  testWidgets('日期缺失不当作全部考完', (tester) async {
    SharedPreferences.setMockInitialValues({
      'guide_seen_exam_manual': true,
      'exam_cache_list': jsonEncode([
        _exam('已考科目', '2000-01-06'),
        _exam('考试待定', ''),
      ]),
    });
    await pumpPage(tester, const Size(320, 720), 1.35);
    expect(find.text('考试日期待确认'), findsOneWidget);
    expect(find.text('考试全部结束'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色模式同样不白屏', (tester) async {
    SharedPreferences.setMockInitialValues({
      'exam_cache_list': jsonEncode([
        _exam('线性代数', '2026-01-06', room: 'C204'),
      ]),
      'exam_cache_semester': '2025-2026 第 1 学期',
      'exam_cache_updated_at': '2026-01-02T10:00:00.000',
    });
    await pumpPage(tester, const Size(390, 844), 1.0, dark: true);
    expect(tester.takeException(), isNull);
    expectBodyHasSize(tester);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('考试全部结束'), findsOneWidget);
  });

  testWidgets('添加考试后立即按考试日期与开始时间排序', (tester) async {
    final now = DateTime.now();
    final near = _date(now.add(const Duration(days: 1)));
    final later = _date(now.add(const Duration(days: 7)));
    SharedPreferences.setMockInitialValues({
      'exam_cache_list': jsonEncode([
        _exam('较晚的考试', later),
        {..._exam('同日下午的考试', near), 'start_time': '15:00'},
        _exam('已结束的考试', '2000-01-06'),
      ]),
      'guide_seen_exam_manual': true,
    });
    await pumpPage(tester, const Size(390, 1080), 1);
    await tester.tap(find.byTooltip('手动添加考试'));
    await tester.pumpAndSettle();
    final fields = tester.widgetList<TextField>(find.descendant(
        of: find.byType(EntryDialog), matching: find.byType(TextField)));
    TextEditingController field(String hint) =>
        fields.singleWhere((f) => f.decoration?.hintText == hint).controller!;
    field('科目名称').text = '新增上午的考试';
    field('选择考试日期').text = near;
    field('开始时间').text = '9:30';
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('新增上午的考试'), lessThan(top('同日下午的考试')));
    expect(top('同日下午的考试'), lessThan(top('较晚的考试')));
    expect(top('较晚的考试'), lessThan(top('已结束的考试')));
    await tester.tap(find.byTooltip('修改考试信息').first);
    await tester.pumpAndSettle();
    final nameField=tester.widgetList<TextField>(find.byType(TextField)).singleWhere((f)=>f.decoration?.hintText=='科目名称');
    expect(nameField.controller!.text,'新增上午的考试');
    nameField.controller!.text='修改后的考试';
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(find.text('新增上午的考试'),findsNothing);
    expect(find.text('修改后的考试'),findsOneWidget);
    await tester.tap(find.byTooltip('删除此考试'));
    await tester.pumpAndSettle();
    expect(find.text('修改后的考试'), findsNothing);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('修改后的考试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
