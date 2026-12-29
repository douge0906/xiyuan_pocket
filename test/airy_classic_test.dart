import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/main.dart' show loadAppearance;
import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/data_wipe.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const custom = Color(0xFF0F6E56);
  const day = Color(0xFFFFEECF);
  const night = Color(0xFF231019);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetAppearanceInMemory();
  });
  tearDown(resetAppearanceInMemory);

  test('未开启、旧配置或开关值损坏时使用原经典', () async {
    for (final config in [
      <String, Object>{},
      {'ui_classic_airy_v1': 'true'},
      {'ui_classic_airy_v1': false},
    ]) {
      SharedPreferences.setMockInitialValues(config);
      await loadAppearance();
      expect(AppTheme.isAiry, isFalse);
      expect(AppTheme.tokensFor(false).isAiry, isFalse);
      expect(AppTheme.primaryColor, AppTheme.defaultPrimary);
    }
  });

  test('仅在经典中生效，切换时日夜缓存、文字和主按钮均正确', () {
    AppTheme.setPrimary(custom);
    AppTheme.setBackground(day);
    AppTheme.setBackgroundDark(night);
    final oldLight = AppTheme.lightTheme;
    final oldDark = AppTheme.darkTheme;
    AppTheme.setAiryClassic(true);
    for (final dark in [false, true]) {
      final t = AppTheme.tokensFor(dark);
      final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
      expect(t.isAiry, isTrue);
      expect(theme.scaffoldBackgroundColor, t.canvas);
      final bars = theme.appBarTheme.systemOverlayStyle!;
      expect(bars.systemNavigationBarColor, t.canvas);
      expect(bars.systemNavigationBarIconBrightness,
          dark ? Brightness.light : Brightness.dark);
      expect(
          bars.statusBarIconBrightness, bars.systemNavigationBarIconBrightness);
      expect(theme, isNot(same(dark ? oldDark : oldLight)));
      for (final ink in [t.ink, t.inkSecondary, t.inkTertiary, t.actionInk]) {
        expect(_contrast(ink, t.surface), greaterThanOrEqualTo(4.5));
      }
      expect(_contrast(t.ctaForeground, t.ctaFill), greaterThanOrEqualTo(4.5));
    }
    for (final style in AppDesignStyle.values.where((s) => !s.isClassic)) {
      AppTheme.setDesignStyle(style);
      expect(AppTheme.isAiry, isFalse);
      for (final dark in [false, true]) {
        final t = AppTheme.tokensFor(dark);
        expect(t.isAiry, isFalse);
        expect(
            t.canvas,
            DesignTokens.of(style,
                    isDark: dark, nativeFinish: AppTheme.nativeFinish)
                .canvas);
      }
    }
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    expect(AppTheme.isAiry, isTrue);
    AppTheme.setAiryClassic(false);
    expect(AppTheme.primaryColor, custom);
    expect(AppTheme.lightTheme.scaffoldBackgroundColor,
        oldLight.scaffoldBackgroundColor);
    expect(AppTheme.darkTheme.scaffoldBackgroundColor,
        oldDark.scaffoldBackgroundColor);
  });

  test('重启恢复试用，关闭后日夜底色、主色和圆角完好', () async {
    await StorageService.saveThemePreferences(
        mode: ThemeMode.dark, primaryColor: custom.toARGB32());
    await StorageService.saveUiBackgroundColor(day);
    await StorageService.saveUiBackgroundColorDark(night);
    await StorageService.saveUiRadiusScale(1.2);
    await StorageService.saveAiryClassic(true);
    await loadAppearance();
    expect(AppTheme.isAiry, isTrue);
    expect(AppTheme.currentMode, ThemeMode.dark);
    expect(AppTheme.primaryColor, AppTheme.tokensFor(true).accent);
    expect(AppTheme.radiusScale, 1.2);
    resetAppearanceInMemory();
    expect(AppTheme.isAiry, isFalse);
    await StorageService.saveAiryClassic(false);
    await loadAppearance();
    expect(AppTheme.primaryColor, custom);
    expect(AppTheme.backgroundSeed(false), day);
    expect(AppTheme.backgroundSeed(true), night);
    expect(AppTheme.radiusScale, 1.2);
  });

  testWidgets('显示设置能往返试用、切换风格和恢复默认，所有操作都保留课表', (tester) async {
    await tester.binding.setSurfaceSize(const Size(340, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await CourseStorage.saveDisplaySettings({
      ...await CourseStorage.loadDisplaySettings(),
      'blockRadius': 14.0,
      'backgroundImage': '/my/photo.jpg',
      'showTeacherOnCard': false,
    });
    await CourseStorage.saveTableAppearance('math', '自选',
        overrides: {'blockPad': 2.0});
    final previous = await CourseStorage.loadDisplaySettings();
    await tester.pumpWidget(ListenableBuilder(
      listenable: AppTheme.appearance,
      builder: (_, __) => MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: const DisplaySettingsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    final trial = find.byKey(const ValueKey('classic-airy'));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tap(trial);
    expect(await StorageService.loadAiryClassic(), isTrue);
    expect(find.text('主题色'), findsNothing);
    expect(find.byType(Slider), findsWidgets);
    await tap(trial);
    expect(find.text('主题色'), findsOneWidget);
    expect(await StorageService.loadAiryClassic(), isFalse);
    await tap(trial);
    await tap(find.byKey(const ValueKey('style-native')));
    expect(AppTheme.isAiry, isFalse);
    expect(trial, findsNothing);
    await tap(find.byKey(const ValueKey('style-classic')));
    expect(tester.widget<SwitchListTile>(trial).value, isTrue);
    await tap(find.text('恢复默认外观'));
    await tap(find.text('恢复'));
    expect(AppTheme.isAiry, isFalse);
    expect(await StorageService.loadAiryClassic(), isFalse);
    expect(await CourseStorage.loadDisplaySettings(), previous);
    final table = await CourseStorage.loadTableAppearance('math');
    expect(table.name, '自选');
    expect(table.overrides['blockPad'], 2.0);
  });
}
