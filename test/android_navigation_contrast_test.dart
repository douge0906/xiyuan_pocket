import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/android_navigation_contrast.dart';

void main() {
  Future<void> show(
    WidgetTester t, {
    bool trial = true,
    Brightness app = Brightness.dark,
    Brightness system = Brightness.light,
    double bottom = 48,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    AppTheme.setAiryClassic(trial);
    t.view.devicePixelRatio = 1;
    t.view.padding = FakeViewPadding(top: 24, bottom: bottom);
    t.platformDispatcher.platformBrightnessTestValue = system;
    addTearDown(() {
      AppTheme.setAiryClassic(false);
      t.view.resetDevicePixelRatio();
      t.view.resetPadding();
      t.platformDispatcher.clearPlatformBrightnessTestValue();
    });
    final theme =
        app == Brightness.dark ? AppTheme.darkTheme : AppTheme.lightTheme;
    await t.pumpWidget(MaterialApp(
      theme: theme.copyWith(platform: platform),
      themeMode: ThemeMode.light,
      builder: (context, child) => AndroidNavigationContrast(child: child!),
      home: Scaffold(
          appBar: AppBar(title: const Text('校历')),
          body: const SafeArea(child: TextField())),
    ));
    await t.pumpAndSettle();
  }

  final layer = find.byWidgetPredicate((w) =>
      w is AnnotatedRegion<SystemUiOverlayStyle> &&
      w.value.statusBarIconBrightness == null &&
      w.value.systemNavigationBarColor != null);
  SystemUiOverlayStyle nav(WidgetTester t) =>
      t.widget<AnnotatedRegion<SystemUiOverlayStyle>>(layer).value;

  for (final dark in [true, false]) {
    testWidgets('三键和状态栏分别适配系统与应用明暗 appDark=$dark', (t) async {
      final brightness = dark ? Brightness.dark : Brightness.light;
      final opposite = dark ? Brightness.light : Brightness.dark;
      await show(t, app: brightness, system: opposite);
      final bar = nav(t);
      expect(t.getSize(layer).height, 48);
      expect(bar.systemNavigationBarIconBrightness, brightness);
      expect(SystemChrome.latestStyle!.statusBarIconBrightness, opposite);
      expect(SystemChrome.latestStyle!.systemNavigationBarColor,
          bar.systemNavigationBarColor);
      // Android 15 模拟器上桌面强制指定的浅色/深色按键。
      final icon = dark ? const Color(0xff45464f) : const Color(0xffc5c6d0);
      final a = icon.computeLuminance() + .05;
      final b = bar.systemNavigationBarColor!.computeLuminance() + .05;
      expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      await t.pumpAndSettle();
      expect(nav(t).systemNavigationBarColor, AppTheme.tokensFor(dark).canvas);
      expect(nav(t).systemNavigationBarIconBrightness, opposite);
    });
  }

  testWidgets('手势跟随应用，输入法占用底部时不绘制，切回三键保留输入', (t) async {
    await show(t, bottom: 24);
    expect(layer, findsNothing);
    expect(SystemChrome.latestStyle!.systemNavigationBarColor,
        AppTheme.tokensFor(true).canvas);
    expect(SystemChrome.latestStyle!.systemNavigationBarIconBrightness,
        Brightness.light);
    await t.enterText(find.byType(TextField), 'plc');
    t.view.padding = const FakeViewPadding(top: 24);
    t.view.viewInsets = const FakeViewPadding(bottom: 288);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    expect(layer, findsNothing);
    t.view.resetViewInsets();
    t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    await t.pumpAndSettle();
    expect(nav(t).systemNavigationBarIconBrightness, Brightness.dark);
    expect(find.text('plc'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('原经典的同色三键区沿用自定义背景', (t) async {
    AppTheme.setBackground(const Color(0xffc7e9dd));
    addTearDown(() => AppTheme.setBackground(null));
    await show(t, trial: false, app: Brightness.light);
    expect(nav(t).systemNavigationBarColor, AppTheme.classicCanvas(false));
    expect(nav(t).systemNavigationBarIconBrightness, Brightness.dark);
  });

  testWidgets('其他风格与非 Android 保持原系统栏', (t) async {
    await show(t, platform: TargetPlatform.iOS);
    expect(layer, findsNothing);
    AppTheme.setDesignStyle(AppDesignStyle.lilacBento);
    addTearDown(() => AppTheme.setDesignStyle(AppDesignStyle.classic));
    await show(t);
    expect(layer, findsNothing);
  });
}
