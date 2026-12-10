import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/tools/exam_query_page.dart';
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

  testWidgets('有缓存数据时能渲染出每一场考试（含已完成/补考/手动）',
      (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'exam_cache_list': jsonEncode([
        _exam('高等数学', _date(now.add(const Duration(days: 7))),
            room: '无锡学院笃学楼 A 座 305 教室（东区最里面那间）', teacher: '张三'),
        // 一场已经考完的：要画斜线 + 「已完成」。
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
  });
}
