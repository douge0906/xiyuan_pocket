import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/main.dart' show loadAppearance;
import 'package:xiyuan_pocket/pages/display_settings_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/theme/page_tint.dart';
import 'package:xiyuan_pocket/widgets/course_background.dart';
import 'package:xiyuan_pocket/widgets/hand_drawn_backgrounds.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    AppTheme.setBackground(null);
    AppTheme.setBackgroundDark(null);
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    CourseStorage.backgroundColorCache = null;
    handDrawnBackgroundNotifier.value = HandDrawnBackground.none;
  });

  test('旧色盘颜色和预设均转换为不透明渐变，日间浅色、夜间暗色', () {
    for (final dark in [false, true]) {
      expect(PageTint.gradient(null, dark), isNull);
      for (final seed in [
        Colors.black,
        Colors.white,
        const Color(0x330000ff),
        const Color(0xff00ff00),
        const Color(0xff1a1a1a),
        for (final p in PageTint.presets)
          if (p.$2 != null) p.$2!,
      ]) {
        final colors = PageTint.gradient(seed, dark)!.colors;
        expect(colors.first, isNot(colors.last));
        for (final c in colors) {
          expect(c.a, 1);
          expect(
              c.computeLuminance(), dark ? lessThan(.085) : greaterThan(.60));
        }
      }
    }
  });

  for (final dark in [false, true]) {
    testWidgets('点选后实时预览，松手保存，冷启动和恢复默认只影响当前模式 dark=$dark', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1500);
      addTearDown(tester.view.reset);
      const other = Color(0xfffaf6ee);
      if (dark) {
        await StorageService.saveUiBackgroundColor(other);
      } else {
        await StorageService.saveUiBackgroundColorDark(other);
      }
      await loadAppearance();
      await tester.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        home: const DisplaySettingsPage(),
      ));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('background-intensity'));
      expect(field, findsNothing);
      await tester.ensureVisible(find.text('晴空'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('晴空'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(field, findsOneWidget);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      final before = AppTheme.backgroundSeed(dark)!;
      expect(before.a, closeTo(.8, .005));
      final gesture = await tester.startGesture(tester.getCenter(field));
      await gesture.moveBy(const Offset(-32, 0));
      await gesture.moveBy(const Offset(-12, 0));
      await tester.pump();
      expect(
          tester
              .widget<StyledPageScaffold>(find.byType(StyledPageScaffold))
              .previewTint!
              .a,
          lessThan(before.a));
      expect(AppTheme.backgroundSeed(dark), before);
      await gesture.up();
      await tester.pumpAndSettle();
      final after = AppTheme.backgroundSeed(dark)!;
      expect(after.a, lessThan(before.a));
      expect(PageTint.matches(after, before), isTrue);
      AppTheme.setBackground(null);
      AppTheme.setBackgroundDark(null);
      await loadAppearance();
      expect(AppTheme.backgroundSeed(dark), after);
      expect(AppTheme.backgroundSeed(!dark), other);
      await tester.tap(find.text('默认'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(AppTheme.backgroundSeed(dark), isNull);
      expect(
          dark
              ? await StorageService.loadUiBackgroundColorDark()
              : await StorageService.loadUiBackgroundColor(),
          isNull);
      expect(AppTheme.backgroundSeed(!dark), other);
    });

    testWidgets('只在经典画布显示底色，独立课表背景优先 dark=$dark', (tester) async {
      const seed = Color(0xb30000ff);
      AppTheme.setBackground(seed);
      AppTheme.setBackgroundDark(seed);
      handDrawnBackgroundNotifier.value = HandDrawnBackground.clouds;
      final expected = PageTint.gradient(seed, dark)!;
      final tint = find.byWidgetPredicate((w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).gradient == expected);
      Future<void> mount(Widget child) async {
        await tester.pumpWidget(MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: child,
        ));
        await tester.pumpAndSettle();
      }

      for (final style in AppDesignStyle.values) {
        AppTheme.setDesignStyle(style);
        await mount(const StyledPageScaffold(body: SizedBox.expand()));
        expect(tint, style.isClassic ? findsOneWidget : findsNothing);
        if (style.isClassic) {
          expect(
              find.descendant(
                  of: tint, matching: find.byType(HandDrawnBackgroundLayer)),
              findsOneWidget);
          expect(Theme.of(tester.element(tint)).scaffoldBackgroundColor,
              expected.colors.last);
        }
      }
      AppTheme.setDesignStyle(AppDesignStyle.classic);
      CourseStorage.backgroundColorCache = 0xffe3f6ff;
      await mount(const CourseBackground(child: SizedBox.expand()));
      expect(tint, findsNothing);
      expect(find.byType(CourseColorCanvas), findsOneWidget);
    });
  }
}
