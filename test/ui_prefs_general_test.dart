import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xiyuan_pocket/services/nav_prefs.dart';
import 'package:xiyuan_pocket/pages/message_settings_page.dart';
import 'package:xiyuan_pocket/widgets/tap_haptics.dart';
import 'package:xiyuan_pocket/widgets/settings_rows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  group('触感与动效档位', () {
    test('五档顺序一致，旧动效滑杆读入后就近取档', () {
      expect(UiPrefs.hapticChoices, ['关闭', '弱', '中', '强', '极强']);
      for (final (value, level) in [
        (0.0, 0),
        (.06, 1),
        (.45, 2),
        (.8, 3),
        (.95, 4)
      ]) {
        UiPrefs.setMotion(value);
        expect(UiPrefs.motionLevel, level);
        expect(UiPrefs.motion, level / 4);
      }
    });

    test('haptics 开关等价于「档位 > 0」', () {
      UiPrefs.setHapticLevel(0);
      expect(UiPrefs.haptics, isFalse);
      UiPrefs.setHapticLevel(1);
      expect(UiPrefs.haptics, isTrue);
    });

    test('hapticLabel 与档位一一对应', () {
      for (var i = 0; i < 5; i++) {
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

    test('六个字体候选项都有显示名', () {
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

    Future<void> openGeneral(WidgetTester tester) async {
      await tester.tap(find.text('通用'));
      await tester.pumpAndSettle();
    }

    Future<void> openLayouts(WidgetTester tester) async {
      await openGeneral(tester);
      await tester.tap(find.text('布局管理'));
      await tester.pumpAndSettle();
    }

    testWidgets('功能五项按顺序排列，退出在最末，消息设置移到布局管理', (tester) async {
      await pumpSettings(tester);
      var y = 0.0;
      for (final name in [
        '功能',
        '消息通知',
        '模式选择',
        '界面与显示',
        '桌面与小组件',
        '通用',
        '隐私与协议'
      ]) {
        final item = find.text(name).hitTestable();
        expect(item, findsOneWidget);
        expect(tester.getTopLeft(item).dy, greaterThan(y));
        y = tester.getBottomLeft(item).dy;
      }
      expect(find.text('消息设置'), findsNothing);
      for (final name in [
        '页面布局',
        '布局管理',
        '首页个性化',
        '语言',
        '清理缓存',
        '清除所有数据与登录状态'
      ]) {
        expect(find.text(name), findsNothing);
      }
      await tester.scrollUntilVisible(find.text('退出登录'), 120,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('退出登录')).dy,
          greaterThan(tester.getBottomLeft(find.text('检查更新')).dy));
      expect(tester.getTopLeft(find.text('帮助与反馈')).dy,
          lessThan(tester.getTopLeft(find.text('检查更新')).dy));
      await tester.drag(find.byType(ListView), const Offset(0, 1400));
      await tester.pumpAndSettle();
      await openLayouts(tester);
      final entries = ['首页个性化', '课表个性化', '服务管理', '底部导航', '消息设置']
          .map((name) => tester.getRect(find.text(name)))
          .toList();
      for (var i = 1; i < entries.length; i++) {
        expect(entries[i].left, entries.first.left);
        expect(entries[i].top, greaterThan(entries[i - 1].bottom));
      }
      await tester.tap(find.text('消息设置'));
      await tester.pumpAndSettle();
      expect(find.byType(MessageSettingsPage), findsOneWidget);
    });

    testWidgets('模式选择可取消，退出极简恢复用户布局', (tester) async {
      await NavPrefs.applyPreset(NavPreset.full);
      await NavPrefs.setHidden(NavPage.message, true);
      final before = NavPrefs.visible;
      await pumpSettings(tester);
      await tester.tap(find.text('模式选择'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(NavPrefs.visible, before);
      for (final minimal in [true, false]) {
        await tester.tap(find.text('模式选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(
            of: find.byType(Dialog),
            matching: find.text(minimal ? '极简模式' : '普通模式')));
        await tester.pumpAndSettle();
        expect(NavPrefs.visible,
            minimal ? [NavPage.course, NavPage.user] : before);
        expect(find.text(minimal ? '极简模式' : '普通模式'), findsOneWidget);
      }
      await NavPrefs.applyPreset(NavPreset.full);
    });

    test('自定义两页布局退出极简时同步恢复普通模式状态', () async {
      await NavPrefs.setVisiblePages({NavPage.course, NavPage.user});
      await NavPrefs.applyPreset(NavPreset.minimal);
      NavPreset? notified;
      void onChanged() => notified = NavPrefs.preset;
      NavPrefs.notifier.addListener(onChanged);
      try {
        await NavPrefs.leaveMinimal();
        expect(notified, NavPreset.custom);
        expect(NavPrefs.visible, [NavPage.course, NavPage.user]);
      } finally {
        NavPrefs.notifier.removeListener(onChanged);
        await NavPrefs.reset();
      }
    });

    testWidgets('布局管理进入课表外观，返回后仍在布局管理', (tester) async {
      await pumpSettings(tester);
      await openLayouts(tester);
      await tester.tap(find.text('课表个性化'));
      await tester.pumpAndSettle();
      expect(find.text('网格与显示'), findsOneWidget);
      expect(find.text('数据'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('布局管理'), findsOneWidget);
    });

    testWidgets('服务管理完整读取用户的隐藏、收藏、分组与排序', (tester) async {
      await StorageService.saveServiceDecidedSeeded();
      await StorageService.saveFavoriteServices([mainServices.first.id]);
      await StorageService.saveHiddenServices([mainServices.last.id]);
      await StorageService.saveServicesGrouped(true);
      await StorageService.saveServiceSortMode('usage');
      await pumpSettings(tester);
      await openLayouts(tester);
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
      expect(tester.getSize(find.text('通用')).height, lessThan(40));
      await tester.tap(find.text('界面与显示'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('界面设计风格'), 100);
      expect(tester.takeException(), isNull);
    });

    testWidgets('通用里直接切换语言', (tester) async {
      await pumpSettings(tester);
      await openGeneral(tester);
      expect(find.text('English'), findsNothing);

      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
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
          onLogout: ({bool wipe = false}) async {
            expect(wipe, isTrue);
            calls++;
          },
          themeMode: ThemeMode.light,
          onThemeChanged: (_) async {},
          primaryColor: ValueNotifier(Colors.black),
          onPrimaryChanged: (_) async {},
        ),
      ));
      await tester.pumpAndSettle();
      await openGeneral(tester);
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
      await tester.tap(reset.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(GeneralSettingsPage), findsNothing);
    });

    testWidgets('页面不抛异常（回归：曾因 containsKey 漏 .id 整页空白）', (tester) async {
      await pumpSettings(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('通用设置页：触感与动效', () {
    Future<void> pumpGeneral(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: TapHapticsScope(child: GeneralSettingsPage())));
      await tester.pumpAndSettle();
    }

    testWidgets('基础设置合为一组，字号实时缩放且没有样例卡片', (tester) async {
      await pumpGeneral(tester);
      final group = find.byType(SettingsCard).first;
      var lastY = 0.0;
      for (final label in ['字体', '字号', '语言', '布局管理']) {
        final row = find.descendant(of: group, matching: find.text(label));
        expect(row, findsOneWidget);
        final y = tester.getCenter(row).dy;
        expect(y, greaterThan(lastY));
        lastY = y;
      }
      expect(find.text('文字'), findsNothing);
      expect(find.text('高等数学'), findsNothing);
      expect(find.textContaining('辅助文字'), findsNothing);
      expect(find.text('播放'), findsNothing);
      expect(find.byType(Slider), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(1.4);
      await tester.pump();
      expect(UiPrefs.textScale, 1.4);
      expect(find.text('140%'), findsOneWidget);
      slider.onChangeEnd!(1.4);
      await tester.pumpAndSettle();
      expect(await StorageService.loadUiTextScale(), 1.4);
    });

    Future<void> tapLevel(WidgetTester tester, String id) async {
      final button = find.byKey(ValueKey('$id-level'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      final title = find.text(id == 'haptic' ? '振动强度' : '动效强度');
      expect(
          tester.getCenter(button).dy, closeTo(tester.getCenter(title).dy, 1));
      expect(
          tester.getCenter(button).dx, greaterThan(tester.getCenter(title).dx));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('动效从极强点回关闭，单个按钮依次切换并保存', (tester) async {
      await pumpGeneral(tester);
      expect(find.byType(SettingsInlineRow), findsNWidgets(2));
      expect(
          find.descendant(
              of: find.byType(SettingsInlineRow),
              matching: find.byType(TextButton)),
          findsNWidgets(2));
      final button = find.byKey(const ValueKey('motion-level'));
      expect(find.descendant(of: button, matching: find.text('极强')),
          findsOneWidget);
      for (final index in [0, 1, 2, 3, 4, 0]) {
        await tapLevel(tester, 'motion');
        expect(UiPrefs.motion, index / 4);
        expect(await StorageService.loadUiMotion(), UiPrefs.motion);
        expect(
            find.descendant(
                of: button, matching: find.text(UiPrefs.hapticChoices[index])),
            findsOneWidget);
      }
    });

    for (final support in ['graded', 'binary', 'unavailable', 'failed']) {
      testWidgets('根据设备能力显示振动选项并使用新档位试震 $support', (tester) async {
        const channel = MethodChannel('xiyuan/haptics');
        final messenger = tester.binding.defaultBinaryMessenger;
        final taps = <int>[];
        var rejected = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'capability') {
            if (support == 'failed') {
              throw PlatformException(code: 'unsupported');
            }
            return rejected ? 'binary' : support;
          }
          taps.add(call.arguments['level'] as int);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await pumpGeneral(tester);
        if (support == 'unavailable') {
          expect(find.byTooltip('此设备不支持振动'), findsOneWidget);
          expect(find.byKey(const ValueKey('haptic-level')), findsNothing);
        } else if (support == 'graded') {
          for (final i in [3, 4, 0, 1, 2]) {
            await tapLevel(tester, 'haptic');
            expect(UiPrefs.hapticLevel, i);
            expect(await StorageService.loadUiHapticLevel(), i);
          }
          expect(taps, [3, 4, 1, 2]);
          rejected = true;
          await tapLevel(tester, 'haptic');
          expect(find.text('开'), findsOneWidget);
        } else {
          expect(find.text('开'), findsOneWidget);
          await tapLevel(tester, 'haptic');
          expect(taps, isEmpty);
          await tapLevel(tester, 'haptic');
          expect(taps, [2]);
        }
      });
    }

    testWidgets('字体使用居中选项，关闭不修改，点选生效并落盘', (tester) async {
      await pumpGeneral(tester);
      for (final close in [true, false]) {
        await tester.tap(find.text('字体'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.text('等宽'), findsOneWidget);
        await tester.tap(close ? find.byTooltip('关闭') : find.text('等宽'));
        await tester.pumpAndSettle();
        expect(UiPrefs.fontFamily, close ? '' : 'monospace');
        expect(find.byType(Dialog), findsNothing);
      }
      expect(await StorageService.loadUiFontFamily(), 'monospace');
    });
  });
}
