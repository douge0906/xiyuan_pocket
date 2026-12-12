import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/pages/general_settings_page.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/pages/service_settings_page.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/ui_prefs.dart';

/// 设置入口、排序与落盘回归。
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

  group('应用设置', () {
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

    testWidgets('页面布局、交互与提醒优先，低频和清除项靠后', (tester) async {
      await pumpSettings(tester);
      for (final name in [
        '页面布局',
        '首页个性化',
        '课表个性化',
        '底部导航',
        '服务管理',
        '外观与字体',
        '触感与动效',
        '语言',
        '桌面小组件',
        '通知提醒'
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('通用设置'), findsNothing);
      final entries = ['首页个性化', '课表个性化', '服务管理', '底部导航']
          .map((name) => tester.getRect(find.text(name)))
          .toList();
      for (var i = 1; i < entries.length; i++) {
        expect(entries[i].left, entries.first.left);
        expect(entries[i].top, greaterThan(entries[i - 1].bottom));
      }
      for (final name in ['检查更新', '个人信息收集清单', '清理缓存', '清除所有数据与登录状态']) {
        await tester.scrollUntilVisible(find.text(name), 120,
            scrollable: find.byType(Scrollable).first);
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('设置直达课表外观，返回后仍在设置页', (tester) async {
      await pumpSettings(tester);
      await tester.tap(find.text('课表个性化'));
      await tester.pumpAndSettle();
      expect(find.text('网格与显示'), findsOneWidget);
      expect(find.text('数据'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('页面布局'), findsOneWidget);
    });

    testWidgets('服务管理完整读取用户的隐藏、收藏、分组与排序', (tester) async {
      await StorageService.saveServiceDecidedSeeded();
      await StorageService.saveFavoriteServices([mainServices.first.id]);
      await StorageService.saveHiddenServices([mainServices.last.id]);
      await StorageService.saveServicesGrouped(true);
      await StorageService.saveServiceSortMode('usage');
      await pumpSettings(tester);
      await tester.tap(find.text('服务管理'));
      await tester.pumpAndSettle();
      final service =
          tester.widget<ServiceSettingsPage>(find.byType(ServiceSettingsPage));
      expect(service.favorites, [mainServices.first.id]);
      expect(service.hidden, [mainServices.last.id]);
      expect(service.grouped, isTrue);
      expect(service.sortMode, 'usage');
    });

    test('未完成引导时只预先隐藏未处理的服务，查看不改数据', () async {
      await StorageService.saveServiceDecided({mainServices.first.id});
      final hidden = await ServiceSettingsPage.managedHidden();
      expect(hidden, isNot(contains(mainServices.first.id)));
      expect(hidden, contains(mainServices.last.id));
      expect(await StorageService.loadServiceDecidedSeeded(), isFalse);
    });

    testWidgets('窄屏大字和深色下设置分组与外观页均可操作', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.4)),
          child: child!,
        ),
        home: SettingsPage(
          onLogout: ({bool wipe = false}) async {},
          themeMode: ThemeMode.dark,
          onThemeChanged: (_) async {},
          primaryColor: ValueNotifier(Colors.black),
          onPrimaryChanged: (_) async {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.text('首页个性化')).height, lessThan(40));
      await tester.tap(find.text('外观与字体'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('字号'), 100);
      expect(tester.takeException(), isNull);
    });

    testWidgets('设置首屏直接切换语言', (tester) async {
      await pumpSettings(tester);
      expect(find.text('English'), findsNothing);

      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
      expect(find.text('中文'), findsWidgets);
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
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(reset), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(reset.hitTestable());
      await tester.pumpAndSettle();
      expect(find.textContaining('已下载资料'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('页面不抛异常（回归：曾因 containsKey 漏 .id 整页空白）', (tester) async {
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

      await tester.ensureVisible(find.text('字体'));
      await tester.pumpAndSettle();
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
