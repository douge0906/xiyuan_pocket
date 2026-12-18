import 'package:xiyuan_pocket/pages/message/message_detail.dart';
import 'package:xiyuan_pocket/widgets/markdown_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/pages/course_table_home_page.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/brief_prefs.dart';
import 'package:xiyuan_pocket/services/inbox_prefs.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/action_panel.dart';
import 'package:xiyuan_pocket/widgets/game_feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(
      {'user_username': 'demo', 'guide_seen_course_import': true}));
  tearDown(() => AppTheme.setDesignStyle(AppDesignStyle.classic));
  Future<void> narrow(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: const TextScaler.linear(1.35)),
                child: child!),
            home: page)));
    await tester.pump();
  }

  testWidgets('搜索中文和英文别名可以直接打开语言选择器', (t) async {
    await narrow(
        t,
        SettingsPage(
            onLogout: ({bool wipe = false}) async {},
            themeMode: ThemeMode.dark,
            onThemeChanged: (_) async {},
            primaryColor: ValueNotifier(Colors.purple),
            onPrimaryChanged: (_) async {}));
    for (final term in ['Language', '语言']) {
      await t.enterText(find.byType(TextField).first, term);
      await t.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is Text && w.data == '语言'),
          findsOneWidget);
    }
    await t.tap(find.byWidgetPredicate((w) => w is Text && w.data == '语言'));
    await t.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    expect(find.text('中文'), findsOneWidget);
  });
  for (final style in AppDesignStyle.values) {
    testWidgets('窄屏大字 $style 长按提示及课程快捷操作', (t) async {
      AppTheme.setDesignStyle(style);
      final now = DateTime.now();
      final week = CourseStorage.teachingWeek(
          now, CourseStorage.defaultSemesterStart(now));
      const title = '复变函数与积分变换Ⅱ';
      await CourseStorage.saveCourses([
        Course(
            id: 'x',
            name: title,
            weekday: now.weekday,
            startSlot: 1,
            endSlot: 2,
            weeks: '$week',
            colorValue: 0xff89adfa)
      ]);
      await narrow(t, const CourseTableHomePage());
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('长按课程'), findsOneWidget);
      expect(t.getBottomLeft(find.text('长按课程')).dy, lessThan(120));
      await t.longPress(find.text(title).first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(ActionPanel), findsOneWidget);
      expect(find.text('仅本次调课'), findsOneWidget);
      expect(find.text('课表历史'), findsOneWidget);
      await t.tap(find.byType(CloseButton).last);
      await t.pumpAndSettle();
      expect(find.text('长按课程'), findsOneWidget);
      await t.tap(find.byTooltip('关闭长按提示'));
      await t.pumpAndSettle();
      expect(find.text('长按课程'), findsNothing);
      expect(find.byType(ActionPanel), findsNothing);
      expect((await CourseStorage.loadCourses()).single.name, title);
    });
  }
  testWidgets('游戏音效开启立即试听，落子有声，关闭不再播放', (t) async {
    const channel = MethodChannel('wxxy/game_sound');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await narrow(t, const Scaffold(body: GameFeedback('gomoku')));
    await t.tap(find.byTooltip('游戏反馈'));
    await t.pumpAndSettle();
    await t.tap(find.text('游戏音效'));
    await t.pumpAndSettle();
    await t.tap(find.text('试听音效'));
    await t.pumpAndSettle();
    GameFeedback.play('gomoku');
    await t.pumpAndSettle();
    expect(calls, List.filled(3, 'gomoku'));
    await t.tap(find.text('游戏音效'));
    await t.pumpAndSettle();
    GameFeedback.play('gomoku');
    await t.pumpAndSettle();
    expect(calls, hasLength(3));
  });
  test('消息切换筛选保留收藏与置顶，关键词和标题搜索共同生效', () async {
    final p = await InboxPrefs.load();
    final m = Message(
        id: 'm', sourceId: 'office', title: 'ABC 期末考试安排', date: '', url: '');
    await p.toggle('fav', m);
    await p.toggle('pin', m);
    await p.put('follow', ['考试']);
    final q = await InboxPrefs.load();
    for (final mode in ['置顶', '收藏']) {
      expect(q.filter([], mode, (_) => false, channel: 'daily', search: 'abc'),
          [m]);
      expect(q.filter([], mode, (_) => false, channel: 'daily', search: '其他'),
          isEmpty);
    }
    expect(q.filter([m, m], '关注', (_) => false, channel: 'daily'), [m]);
    await p.put('block', ['期末']);
    expect(q.filter([m], '关注', (_) => true, channel: 'daily'), isEmpty);
  });
  test('默认不展示成绩分数，保存过的提醒阈值优先', () async {
    final p = await BriefPrefs.load();
    expect(p['grade'], 1);
    expect(p['work'], 2);
    expect(p['card'], 10);
    await p.set('grade', -1);
    await p.set('card', 0);
    final q = await BriefPrefs.load();
    expect(q['grade'], -1);
    expect(q['card'], 0);
  });
  testWidgets('消息详情使用正文字号，收藏后菜单切换为取消收藏', (t) async {
    final p = await InboxPrefs.load();
    await p.put('size', 22);
    final m =
        Message(id: '123', sourceId: 'abc', title: '通知', date: '', url: '');
    await narrow(
        t,
        MessageDetailPage(
            message: m,
            sourceName: '教务处',
            loader: (_) async => const MessageDetail(
                id: '123',
                sourceId: 'abc',
                title: '通知',
                date: '',
                author: '',
                url: '',
                content: '正文内容')));
    await t.pumpAndSettle();
    expect(t.widget<MarkdownBody>(find.byType(MarkdownBody)).fontSize, 22);
    await t.tap(find.byTooltip('消息操作'));
    await t.pumpAndSettle();
    await t.tap(find.text('收藏'));
    await t.pumpAndSettle();
    expect(p.saved('fav'), [m]);
    await t.tap(find.byTooltip('消息操作'));
    await t.pumpAndSettle();
    expect(find.text('取消收藏'), findsOneWidget);
  });
}
