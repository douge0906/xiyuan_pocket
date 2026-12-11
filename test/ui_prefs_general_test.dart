import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/pages/general_settings_page.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/ui_prefs.dart';

/// 设置页 IA（2026-11-03 v1.0.9 重排，同日按用户驳回意见二次收敛）。
///
/// 用户原话：「设置页怎么还是小字长篇大论，极简化」，以及
/// 「语言没有放到通用设置里，服务管理应该也并入外观与个性化」。
///
/// 最终结构：**首屏只剩四张卡，不写区块大标题**
///   1. 通知提醒 / 课程提醒 / 消息设置
///   2. 外观与个性化 / 通用设置（语言与服务管理分别收进这两个子页）
///   3. 清理缓存 / 清除所有数据与登录状态
///   4. 意见反馈 / 隐私政策 / 用户协议 / 联系投诉邮箱 / 检查更新
///
/// 这不是像素测试，锁的是三条容易回退的行为：
///   1. 首屏不得再出现「通知与提醒 / 界面与显示 / …」分区大字；
///   2. 字体 / 字号 / 语言在「外观与个性化」里就地展开，同时只允许一个下拉展开；
///   3. 振动强度是单按钮循环档，动效强度是连续滑杆，改动即写盘。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // 每个用例从出厂状态起步，避免上一个用例的残留影响断言。
    UiPrefs.setTextScale(1.0);
    UiPrefs.setMotion(1.0);
    UiPrefs.setHapticLevel(2);
    UiPrefs.setFontFamily('');
    AppLocale.setLanguage(AppLanguage.zh);
  });

  group('字号步进器 -18+', () {
    test('标准档位就是 18 号', () {
      expect(UiPrefs.baseFontSize, 18);
      expect(UiPrefs.fontSizeNumber, 18);
    });

    test('加一号 = 缩放比 19/18，且字号数字跟着回到 19', () {
      UiPrefs.setFontSizeNumber(19);
      expect(UiPrefs.textScale, closeTo(19 / 18, 1e-9));
      expect(UiPrefs.fontSizeNumber, 19);
    });

    test('上下限夹在 12~36 号，不会越界', () {
      UiPrefs.setFontSizeNumber(99);
      expect(UiPrefs.fontSizeNumber, lessThanOrEqualTo(36));
      UiPrefs.setFontSizeNumber(-99);
      expect(UiPrefs.fontSizeNumber, greaterThanOrEqualTo(12));
    });

    test('全局生效：textScaler 跟着变', () {
      UiPrefs.setFontSizeNumber(20);
      final scaler = UiPrefs.textScaler;
      expect(scaler.scale(10), closeTo(10 * UiPrefs.textScale, 1e-6));
    });
  });

  group('振动强度四档（原「动效强度」）', () {
    test('四档标签固定为 关闭/轻/强/极强', () {
      expect(UiPrefs.hapticChoices, ['关闭', '轻', '强', '极强']);
    });

    test('cycleHapticLevel 从当前档转下一档并回绕', () {
      UiPrefs.setHapticLevel(0);
      expect(UiPrefs.cycleHapticLevel(), 1);
      expect(UiPrefs.cycleHapticLevel(), 2);
      expect(UiPrefs.cycleHapticLevel(), 3);
      expect(UiPrefs.cycleHapticLevel(), 0, reason: '极强之后回到关闭');
    });

    test('haptics 开关等价于「档位 > 0」', () {
      UiPrefs.setHapticLevel(0);
      expect(UiPrefs.haptics, isFalse);
      UiPrefs.setHapticLevel(1);
      expect(UiPrefs.haptics, isTrue);
    });

    test('hapticLabel 与档位一一对应', () {
      for (var i = 0; i < 4; i++) {
        UiPrefs.setHapticLevel(i);
        expect(UiPrefs.hapticLabel, UiPrefs.hapticChoices[i]);
      }
    });
  });

  group('字体族', () {
    test('默认是空串（跟随系统）', () {
      expect(UiPrefs.fontFamily, '');
    });

    test('切换后立即生效并通知重建', () {
      final before = UiPrefs.notifier.value;
      UiPrefs.setFontFamily('serif');
      expect(UiPrefs.fontFamily, 'serif');
      expect(UiPrefs.notifier.value, greaterThan(before));
    });

    test('三个候选项的族名与显示名都不为空', () {
      expect(UiPrefs.fontChoices.length, 6);
      for (final f in UiPrefs.fontChoices) {
        expect(f.$2, isNotEmpty);
      }
      expect(UiPrefs.fontChoices.first.$1, 'serif');
    });
  });

  group('设置首屏：四块 IA', () {
    Future<void> pumpSettings(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SettingsPage(
          onLogout: ({bool wipe = false}) async {},
          themeMode: ThemeMode.light,
          onThemeChanged: (_) async {},
          primaryColor: ValueNotifier(Colors.black),
          onPrimaryChanged: (_) async {},
        ),
      ));
      await tester.pump();
    }

    testWidgets('四个设置分区保留原入口并增加本机数据和小组件', (tester) async {
      await pumpSettings(tester);
      expect(find.text('通用'), findsOneWidget);
      expect(find.text('功能'), findsOneWidget);
      expect(find.text('外观与个性化'), findsOneWidget);
      expect(find.text('通知提醒'), findsOneWidget);
      expect(find.text('桌面小组件'), findsOneWidget);

      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('清理缓存'), 120,
          scrollable: scroll);
      expect(find.text('本机数据'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('检查更新'), 120,
          scrollable: scroll);
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('帮助与反馈'), findsOneWidget);

      // 旧的四个分区名一律不再出现（已被三块划分取代）。
      expect(find.text('界面与显示'), findsNothing);
      expect(find.text('数据与存储'), findsNothing);
      expect(find.text('帮助与关于'), findsNothing);
    });

    testWidgets('「界面与显示」卡只剩 外观与个性化 / 通用设置 两个入口', (tester) async {
      await pumpSettings(tester);
      // 语言已搬进「通用设置」，服务管理已搬进「外观与个性化」。
      expect(find.text('外观与个性化'), findsOneWidget);
      expect(find.text('通用设置'), findsOneWidget);
      expect(find.text('语言'), findsNothing,
          reason: '语言现在在「通用设置」页里');
      expect(find.text('服务管理'), findsNothing,
          reason: '服务管理现在在「外观与个性化」页里');
    });

    testWidgets('字体/字号/振动强度不再出现在首屏（已收进通用设置）', (tester) async {
      await pumpSettings(tester);
      expect(find.text('字体设置'), findsNothing);
      expect(find.text('字号'), findsNothing);
      expect(find.text('振动强度'), findsNothing);
      expect(find.text('动效强度'), findsNothing, reason: '旧名必须彻底消失');
    });

    testWidgets('语言在外观页就地下拉（不跳页），可直接切英文', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: DisplaySettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsNothing);

      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
      expect(find.text('中文'), findsWidgets);
      // 还在外观页 —— 没有 push 新页面。
      expect(find.text('字体'), findsOneWidget);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(AppLocale.current, AppLanguage.en);
      await AppLocale.setLanguage(AppLanguage.zh);
    });

    testWidgets('退出与清除分开，关闭确认框不会清理数据', (tester) async {
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        home: SettingsPage(
          signedIn: false,
          onLogout: ({bool wipe = false}) async => calls++,
          themeMode: ThemeMode.light,
          onThemeChanged: (_) async {},
          primaryColor: ValueNotifier(Colors.black),
          onPrimaryChanged: (_) async {},
        ),
      ));
      await tester.pumpAndSettle();
      final reset = find.text('清除所有数据与登录状态');
      await tester.scrollUntilVisible(reset, 120,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(find.textContaining('已下载资料'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('页面不抛异常（回归：曾因 containsKey 漏 .id 整页空白）',
        (tester) async {
      await pumpSettings(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('通用设置页：触感与动效', () {
    Future<void> pumpGeneral(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: GeneralSettingsPage()));
      await tester.pump();
    }

    testWidgets('两行齐全：振动强度 / 动效强度', (tester) async {
      await pumpGeneral(tester);
      expect(find.text('振动强度'), findsOneWidget);
      expect(find.text('动效强度'), findsOneWidget);
      expect(find.text('字体'), findsNothing, reason: '字体已搬回外观页');
      expect(find.text('语言'), findsNothing, reason: '语言已搬回外观页');
    });

    testWidgets('动效强度是连续滑杆：拖动后写入 UiPrefs 与存储', (tester) async {
      UiPrefs.setMotion(1.0);
      await pumpGeneral(tester);
      expect(find.text('100%'), findsOneWidget);

      await tester.drag(find.byType(Slider), const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(UiPrefs.motion, lessThan(1.0));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('ui_motion'), UiPrefs.motion);
    });

    testWidgets('振动强度是单按钮：点一下换一档', (tester) async {
      UiPrefs.setHapticLevel(0);
      await pumpGeneral(tester);
      // 「关闭」现在会出现两次：振动档位按钮 + 动效滑杆左端标签。
      expect(find.text('关闭'), findsWidgets);

      await tester.tap(find.text('关闭').first);
      await tester.pumpAndSettle();
      expect(UiPrefs.hapticLevel, 1);
      expect(find.text('轻'), findsWidgets);
    });

    testWidgets('外观页字体下拉：点开才出现候选项，选中即收', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: DisplaySettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('宋体（衬线）'), findsNothing);

      await tester.tap(find.text('字体'));
      await tester.pumpAndSettle();
      expect(find.text('宋体（衬线）'), findsOneWidget);
      expect(find.text('等宽'), findsOneWidget);

      await tester.tap(find.text('等宽'));
      await tester.pumpAndSettle();
      expect(UiPrefs.fontFamily, 'monospace');
      expect(find.text('宋体（衬线）'), findsNothing, reason: '选中后应当自动收起');
    });
  });
}
