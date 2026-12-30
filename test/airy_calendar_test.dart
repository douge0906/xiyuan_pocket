import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/tools/xyl_calendar_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/study_agenda.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'guide_seen_feature_calendar': true});
    AppTheme.setAiryClassic(true);
  });

  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> show(WidgetTester t, DateTime day,
      {bool monthly = true,
      double scale = 1,
      bool english = false,
      bool dark = false,
      Size size = const Size(390, 844)}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    if (english) await AppLocale.setLanguage(AppLanguage.en);
    await t.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: XylCalendarPage(
            monthly: monthly,
            now: () => day,
            loadAgenda: () async => StudyAgenda(
                  start: DateTime(2026, 9, 7),
                  exams: const [
                    {
                      'date': '2026-12-31',
                      'name': '模拟电路',
                      'start_time': '08:00'
                    },
                    {'date': '2027-01-08', 'name': '电机学', 'start_time': '10:00'}
                  ],
                ))));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets('隐藏日程同时移除考试倒计时、日期标记和详情，再打开可恢复', (t) async {
    await show(t, DateTime(2026, 12, 30));
    expect(find.textContaining('第 17 周'), findsOneWidget);
    expect(find.textContaining('距寒假 19 天'), findsOneWidget);
    expect(find.textContaining('本周有考试'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('12 月 31 日.*有日程')), findsOneWidget);
    await tap(t, find.text('个人日程'));
    expect(find.textContaining('本周有考试'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('12 月 31 日.*有日程')), findsNothing);
    await tap(t, find.text('31'));
    expect(find.textContaining('模拟电路'), findsNothing);
    expect(find.text('查看该周课表'), findsOneWidget);
    expect(find.text('添加待办'), findsOneWidget);
    await tap(t, find.byType(CloseButton));
    await tap(t, find.text('学期视图'));
    expect(find.textContaining('本周有考试'), findsNothing);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -1160));
    await t.pumpAndSettle();
    expect(find.text('个人日程已隐藏').hitTestable(), findsOneWidget);
    await tap(t, find.text('月视图'));
    await tap(t, find.text('个人日程'));
    await tap(t, find.text('31'));
    expect(find.textContaining('模拟电路'), findsOneWidget);
  });

  testWidgets('详情打开时切换账号，移除上一个账号的日程', (t) async {
    final revision = StorageService.accountRevision;
    final previous = revision.value;
    addTearDown(() => revision.value = previous);
    await show(t, DateTime(2026, 12, 30));
    await tap(t, find.text('31'));
    expect(find.textContaining('模拟电路'), findsOneWidget);
    revision.value++;
    await t.pumpAndSettle();
    expect(find.textContaining('模拟电路'), findsNothing);
    await tap(t, find.text('查看该周课表'));
    expect(find.byType(XylCalendarPage), findsOneWidget);
  });

  testWidgets('跨年切月保留元旦的日期，切换学期后可直接回今天', (t) async {
    await show(t, DateTime(2026, 12, 30));
    await tap(t, find.byTooltip('下月'));
    expect(find.text('2027 年 1 月'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tap(t, find.text('1'));
    expect(find.textContaining('元旦'), findsWidgets);
    expect(find.textContaining('第 17 周'), findsWidgets);
    await tap(t, find.byType(CloseButton));
    await tap(t, find.text('第二学期'));
    expect(find.text('2027 年 2 月'), findsOneWidget);
    expect(find.textContaining('尚未开始'), findsOneWidget);
    expect(find.text('距开课 54 天'), findsOneWidget);
    expect(find.textContaining('距暑假'), findsNothing);
    await tap(t, find.byTooltip('回到今天'));
    expect(find.text('2026 年 12 月'), findsOneWidget);
    expect(find.text('30').hitTestable(), findsOneWidget);
    await tap(t, find.text('学期视图'));
    await tap(t, find.byTooltip('回到今天'));
    expect(find.bySemanticsLabel(RegExp('12 月 30 日.*今天')).hitTestable(),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final (d, label) in [
    (DateTime(2026, 9, 1), '距开课 6 天'),
    (DateTime(2026, 9, 6), '明天开课'),
    (DateTime(2027, 1, 17), '明天放寒假'),
    (DateTime(2027, 1, 18), '距下学期开课 35 天'),
    (DateTime(2027, 2, 21), '明天开课'),
    (DateTime(2027, 2, 22), '距暑假 133 天'),
  ]) {
    testWidgets('只提示最近的校历节点 $d · $label', (t) async {
      await show(t, d);
      expect(find.text(label), findsOneWidget);
    });
  }

  for (final (d, s) in [
    (DateTime(2026, 9, 1), '报到周'),
    (DateTime(2026, 9, 7), '第 1 周'),
    (DateTime(2027, 2, 21), '寒假'),
    (DateTime(2027, 2, 22), '第 1 周'),
    (DateTime(2027, 7, 5), '暑假'),
    (DateTime(2028, 1, 5), '已结束'),
  ]) {
    testWidgets('学期边界 $d 显示 $s', (t) async {
      await show(t, d);
      expect(find.textContaining(s), findsWidgets);
      expect(find.byType(CampusDeer), findsOneWidget);
      if (d.year == 2028) expect(find.byTooltip('回到今天'), findsNothing);
      if (s == '寒假' || s == '暑假') {
        expect(find.textContaining('距$s'), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }

  for (final en in [false, true]) {
    testWidgets('小屏双倍字号切换学期和月份，节假日日期可读 · $en', (t) async {
      await show(t, DateTime(2027, 1, 1),
          size: const Size(320, 690), scale: 2, english: en, dark: en);
      expect(t.takeException(), isNull);
      await tap(t, find.text('1'));
      expect(find.textContaining(S.tr('元旦')), findsWidgets);
      await tap(t, find.byType(CloseButton));
      await tap(t, find.text(S.tr('学期视图')));
      await tap(t, find.text(S.tr('第二学期')));
      await tap(t, find.byTooltip(S.tr('回到今天')));
      final anchor =
          find.bySemanticsLabel(RegExp(en ? 'Jan 1.*Today' : '1 月 1 日.*今天'));
      expect(anchor.hitTestable(), findsOneWidget);
      expect(find.text(en ? 'Dec–Jan' : '12→1'), findsOneWidget);
      // 跳到第 17 周以后，星期表头仍在当前日期上方。
      final weekday = find.text(S.tr('五'));
      expect(t.getTopLeft(weekday).dy, greaterThanOrEqualTo(0));
      expect(t.getBottomLeft(weekday).dy, lessThan(t.getTopLeft(anchor).dy));
      // 直接点已定位的日期，避免 ensureVisible 把日期再次滚到固定表头下面。
      await t.tap(anchor);
      await t.pumpAndSettle();
      expect(find.textContaining(S.tr('元旦')), findsWidgets);
      await tap(t, find.byType(CloseButton));
      await tap(t, find.widgetWithText(TextButton, S.tr('月视图')));
      expect(
          find.textContaining(S.trArgs('第 {n} 周', {'n': 17})), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
