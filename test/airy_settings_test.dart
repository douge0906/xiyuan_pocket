import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/widgets/settings_rows.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const trialKey = ValueKey('classic-airy');

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: '掌上锡院',
        packageName: 'test.app',
        version: '1.0',
        buildNumber: '1',
        buildSignature: '');
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> settings(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 690);
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!),
        home: SettingsPage(
          onLogout: ({bool wipe = false}) async {},
          themeMode: AppTheme.currentMode,
          onThemeChanged: (mode) async {},
          primaryColor: AppTheme.primaryNotifier,
          onPrimaryChanged: (color) async {},
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t, String q) async {
    await t.enterText(find.byType(TextField).first, q);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('从中文试用关键词找到开关，导航不改变已选开关或主题', (t) async {
    AppTheme.setAiryClassic(false);
    await settings(t);
    await search(t, '试用');
    await t.tap(find.text('轻盈紫'));
    await t.pumpAndSettle();
    expect(find.byType(DisplaySettingsPage), findsOneWidget);
    expect(find.byKey(trialKey).hitTestable(), findsOneWidget);
    expect(t.widget<SwitchListTile>(find.byKey(trialKey)).value, isFalse);
    expect(AppTheme.isAiry, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('英文搜索支持本地化标题、中文别名、清空和空状态返回', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    await settings(t);
    await search(t, 'ThEmE');
    expect(find.text('Theme · Appearance and dark mode'), findsOneWidget);
    await search(t, '试用');
    expect(find.text('Airy Violet'), findsOneWidget);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.text('Results · 1'), findsNothing);
    await search(t, 'not-a-real-setting');
    expect(find.text('No matching settings'), findsOneWidget);
    expect(find.byType(DeerArt), findsOneWidget);
    await t.tap(find.text('Show all settings'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty);
    await search(t, 'Airy Violet');
    await t.tap(find.widgetWithText(SettingsEntryRow, 'Airy Violet'));
    await t.pumpAndSettle();
    expect(find.byKey(trialKey).hitTestable(), findsOneWidget);
    expect(t.widget<SwitchListTile>(find.byKey(trialKey)).value, isTrue);
    expect(
        find.descendant(
            of: find.byType(DesignStyleMiniPreview),
            matching: find.byType(CampusDeer)),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('试用入口等待软键盘收起，已可见时不滚动，避开三键导航', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    t.view.viewInsets = const FakeViewPadding(bottom: 490);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const DisplaySettingsPage(locateTrial: true),
    ));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding();
    t.view.padding = const FakeViewPadding(bottom: 48);
    await t.pumpAndSettle();
    final scroll = find.byType(SingleChildScrollView).first;
    expect(t.getBottomLeft(scroll).dy, lessThanOrEqualTo(844 - 48));
    final tile = t.element(find.byKey(trialKey));
    expect(Scrollable.of(tile).position.pixels, 0);
    expect(find.byKey(trialKey).hitTestable(), findsOneWidget);
    await t.drag(scroll, const Offset(0, -245));
    await t.pumpAndSettle();
    final offset = Scrollable.of(tile).position.pixels;
    expect(offset, greaterThan(0));
    t.view.padding = const FakeViewPadding(bottom: 12);
    await t.pumpAndSettle();
    expect(Scrollable.of(tile).position.pixels, offset);
    expect(t.takeException(), isNull);
  });

  testWidgets('搜索试用不会替非经典风格切换外观', (t) async {
    AppTheme.setDesignStyle(AppDesignStyle.evenKeel);
    await settings(t);
    await search(t, '紫色');
    await t.tap(find.text('轻盈紫'));
    await t.pumpAndSettle();
    expect(find.text('选择默认经典后，可在此试用轻盈紫。'), findsOneWidget);
    expect(find.byKey(trialKey), findsNothing);
    expect(AppTheme.designStyle, AppDesignStyle.evenKeel);
    expect(t.takeException(), isNull);
  });
}
