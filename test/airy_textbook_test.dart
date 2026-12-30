import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/academic_term.dart';
import 'package:xiyuan_pocket/pages/tools/textbook_page.dart';
import 'package:xiyuan_pocket/providers/user_config_provider.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/campus/jwgl_client.dart'
    show CampusException;
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/textbook_storage.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/widgets/semester_picker.dart';

class _User extends UserConfigNotifier {
  _User({this.bound = true});
  final bool bound;
  @override
  UserConfig build() => UserConfig(username: bound ? 'example' : '');
}

Map<String, dynamic> _result(List<Map<String, dynamic>> rows) => {
      'data': {'books': rows}
    };

void main() {
  final term = currentAcademicTerm();
  const copyText = '控制系统 / PLC / 实验练习';
  final rows = <Map<String, dynamic>>[
    {
      'name': '电气控制',
      'book': copyText,
      'teacher': '王老师',
      'term': term.xqm,
      'semester': '${term.year}-${term.year + 1}'
    },
    {
      'name': '线性代数',
      'book': '线性代数讲义',
      'teacher': '林老师',
      'raw': {'debug': 'hiddenOnly'}
    },
    {'name': ' 实验课 ', 'book': ' \t '},
    {'name': '旧学年', 'book': '过期', 'semester': '${term.year - 2}学年'},
    {'name': '其他学期', 'book': '过期', 'term': term.term == 3 ? '第2学期' : '第一学期'},
  ];
  final requests = <String>[];
  late Future<Map<String, dynamic>> Function() response;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
    requests.clear();
    response = () async => _result(rows);
  });
  tearDown(() async {
    await AppLocale.setLanguage(AppLanguage.zh);
    AppTheme.setAiryClassic(false);
  });
  Future<void> show(WidgetTester t,
      {bool bound = true,
      String? course,
      bool dark = false,
      bool english = false,
      Size size = const Size(390, 1100),
      double scale = 1,
      bool settle = true}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.view.padding = const FakeViewPadding(bottom: 48, top: 24);
    addTearDown(t.view.reset);
    if (english) await AppLocale.setLanguage(AppLanguage.en);
    await t.pumpWidget(ProviderScope(
        overrides: [
          userConfigProvider.overrideWith(() => _User(bound: bound)),
          textbookApiProvider.overrideWithValue((
              {String username = '',
              String password = '',
              required String xnm,
              required String xqm}) async {
            requests.add('$xnm/$xqm');
            return response();
          }),
        ],
        child: MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: TextbookPage(courseName: course))));
    await t.pump();
    if (settle) await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t, String q) async {
    await t.enterText(find.byType(TextField), q);
    await t.pumpAndSettle();
  }

  testWidgets('只展示已选学期有书目的课程，支持教材、课程、教师组合本地检索', (t) async {
    await show(t);
    expect(requests, ['${term.xnm}/${term.xqm}']);
    expect(t.widget<CampusDeer>(find.byType(CampusDeer)).scene,
        CampusScene.textbooks);
    expect(find.text('2 条教材记录'), findsOneWidget);
    for (final hidden in ['实验课', '旧学年', '其他学期', '过期']) {
      expect(find.text(hidden), findsNothing);
    }
    for (final q in ['  plc  ', '王老师', '电气', '王  PLC 控制']) {
      await search(t, q);
      expect(find.text('找到 1 条，共 2 条'), findsOneWidget);
      expect(find.text(copyText), findsOneWidget);
      expect(find.text('线性代数'), findsNothing);
    }
    await search(t, 'hiddenOnly');
    expect(find.text('没有找到匹配的教材'), findsOneWidget);
    await tap(t, find.byTooltip('清除搜索'));
    expect(find.text('线性代数'), findsOneWidget);
    expect(requests, hasLength(1));
  });

  testWidgets('从课表进入只过滤当前课程，搜索和清空都不会扩展范围', (t) async {
    await show(t, course: ' 电气控制 ');
    expect(find.text('1 条教材记录'), findsOneWidget);
    expect(find.text('线性代数'), findsNothing);
    await search(t, '林老师');
    expect(find.text('没有找到匹配的教材'), findsOneWidget);
    await tap(t, find.text('清除搜索'));
    expect(find.text(copyText), findsOneWidget);
    expect(find.text('线性代数'), findsNothing);
    expect((await TextbookStorage.loadBooks()).length, rows.length,
        reason: '课表的局部过滤不能覆盖整学期的缓存');
  });

  testWidgets('复制仅写入当前教材字段', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await show(t, course: '电气控制');
    await tap(t, find.byTooltip('复制教材信息'));
    expect(copied, copyText);
    expect(find.byTooltip('已复制教材信息'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await t.pump(const Duration(seconds: 3));
    expect(find.byTooltip('复制教材信息'), findsOneWidget);
  });

  testWidgets('剪贴板不可用时明确提示，不能显示成功', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'denied');
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await show(t, course: '电气控制');
    await tap(t, find.byTooltip('复制教材信息'));
    expect(find.text('教材信息复制失败，请重试'), findsOneWidget);
    expect(find.byTooltip('已复制教材信息'), findsNothing);
  });

  testWidgets('有缓存不主动请求，刷新失败保留列表并明确提示，不泄漏原始响应', (t) async {
    await TextbookStorage.saveBooks(rows);
    response = () => throw Exception('private response');
    await show(t);
    expect(requests, isEmpty);
    expect(find.textContaining('缓存于'), findsOneWidget);
    await tap(t, find.byTooltip('刷新教材'));
    expect(find.text('未能刷新，已保留上次的教材记录'), findsOneWidget);
    expect(find.text('电气控制'), findsOneWidget);
    expect(find.textContaining('private response'), findsNothing);
    expect(requests, hasLength(1));
  });

  testWidgets('区分接口异常、登录失效和教务返回空列表，可重试', (t) async {
    response = () async => {
          'data': {'success': false, 'books': []}
        };
    await show(t);
    expect(find.text('查询失败，请稍后重试'), findsOneWidget);
    expect(find.text('暂无教材'), findsNothing);
    response =
        () => throw CampusException('private response', needRelogin: true);
    await tap(t, find.text('重新获取'));
    expect(find.text('请到「我的」重新登录后刷新教材'), findsOneWidget);
    expect(find.textContaining('private response'), findsNothing);
    response = () async => _result([]);
    await tap(t, find.text('重新获取'));
    expect(find.text('暂无教材'), findsOneWidget);
    expect(find.text('选择学期'), findsOneWidget);
    expect(requests, hasLength(3));
  });

  testWidgets('深链只提示当前课程没有教材，不错误宣称全学期无记录', (t) async {
    await show(t, course: '物理实验');
    expect(find.text('本学期未查到「物理实验」的教材'), findsOneWidget);
    expect(find.text('线性代数'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('未登录不读取其他身份的书目或请求教务', (t) async {
    await TextbookStorage.saveBooks(rows);
    await show(t, bound: false);
    expect(find.text('请先登录统一认证账号'), findsOneWidget);
    expect(find.text('电气控制'), findsNothing);
    expect(find.byTooltip('刷新教材'), findsNothing);
    expect(requests, isEmpty);
  });

  testWidgets('切学期先读目标学期的缓存，收起搜索，手动刷新只发一次', (t) async {
    final prev = term.previous;
    await TextbookStorage.saveBooks(rows);
    await TextbookStorage.saveBooks([
      {'name': '上学期课程', 'book': '物理讲义'}
    ], year: prev.xnm, term: prev.xqm);
    final ready = Completer<Map<String, dynamic>>();
    response = () => ready.future;
    await show(t);
    await search(t, '王老师');
    await tap(t, find.text(shortTermLabel(term)));
    final picker = t.widget<CupertinoPicker>(find.byType(CupertinoPicker));
    picker.scrollController!.jumpToItem(1);
    await t.pumpAndSettle();
    await t.tap(find.text('确定'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    expect(find.text('上学期课程'), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse, reason: '切学期后不应重新弹出输入法');
    expect(find.text('电气控制'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await t.tap(find.byTooltip('刷新教材'));
    await t.pump();
    expect(requests, ['${prev.xnm}/${prev.xqm}']);
    ready.complete(_result([
      {'name': '新数据', 'book': '新讲义'}
    ]));
    await t.pumpAndSettle();
    expect(find.text('新数据'), findsOneWidget);
    expect(find.text('上学期课程'), findsNothing);
    expect(find.textContaining('缓存于'), findsNothing);
    expect((await TextbookStorage.loadBooks()).first['name'], '电气控制');
    expect(
        (await TextbookStorage.loadBooks(year: prev.xnm, term: prev.xqm))
            .first['name'],
        '新数据');
  });

  testWidgets('刷新期间账号切换，旧列表、搜索词及迟到响应都不展示', (t) async {
    final revision = StorageService.accountRevision;
    final before = revision.value;
    addTearDown(() => revision.value = before);
    await TextbookStorage.saveBooks(rows);
    final gate = Completer<Map<String, dynamic>>();
    response = () => gate.future;
    await show(t);
    await search(t, 'PLC');
    await t.tap(find.byTooltip('刷新教材'));
    await t.pump();
    revision.value++;
    await t.pump();
    expect(find.text('账号已切换，请重新打开页面'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('电气控制'), findsNothing);
    gate.complete(_result([
      {'name': '迟到结果', 'book': '未授权行'}
    ]));
    await t.pumpAndSettle();
    expect(find.text('迟到结果'), findsNothing);
    expect((await TextbookStorage.loadBooks()).first['name'], '电气控制');
  });

  testWidgets('等待时计时，退出后停止计时并忽略未完成的请求', (t) async {
    final gate = Completer<Map<String, dynamic>>();
    response = () => gate.future;
    await show(t, settle: false);
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('已等待 2 秒'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    gate.complete(_result(rows));
    await t.pump(const Duration(seconds: 3));
    expect(t.takeException(), isNull);
    expect(await TextbookStorage.loadBooks(), isEmpty);
  });

  for (final en in [false, true]) {
    testWidgets('320 宽双倍字号，长状态、书名、教室和课程名可换行 · en=$en', (t) async {
      const name = '电气工程及其自动化专业综合设计与电力电子实习（含课程设计）';
      const state = '不在预订时间内，请关注下一次开放时间';
      response = () async => _result([
            {
              'name': name,
              'status': state,
              'teacher': '王老师、周老师、张老师',
              'book': '电气工程及其自动化专业综合设计与电力电子实习（含课程设计） / 第二版',
              'classroom': '工程训练中心 302、实验楼 201'
            }
          ]);
      await show(t,
          english: en, dark: en, size: const Size(320, 640), scale: 2);
      expect(find.text(name), findsOneWidget);
      expect(find.text(state), findsOneWidget);
      expect(find.text(S.tr('查找教材')), findsOneWidget);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
