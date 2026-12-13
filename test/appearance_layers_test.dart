import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/app_card.dart';
import 'package:xiyuan_pocket/widgets/course_background.dart';
import 'package:xiyuan_pocket/widgets/course_day_header.dart';
import 'package:xiyuan_pocket/widgets/hand_drawn_backgrounds.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

typedef _Pixel = Color Function(int x, int y);

Future<_Pixel> _capture(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final pixel = await tester.runAsync<_Pixel>(() async {
    final image = await boundary.toImage();
    try {
      final width = image.width;
      final bytes =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return (int x, int y) {
        final offset = 4 * (width * y + x);
        return Color.fromARGB(
            bytes.getUint8(offset + 3),
            bytes.getUint8(offset),
            bytes.getUint8(offset + 1),
            bytes.getUint8(offset + 2));
      };
    } finally {
      image.dispose();
    }
  });
  return pixel!;
}

double _contrast(Color ink, Color bg) {
  final a = ink.computeLuminance(), b = bg.computeLuminance();
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

Widget _scene(GlobalKey key, bool dark, Widget child) => MaterialApp(
      themeAnimationDuration: Duration.zero,
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      home: Center(
          child: RepaintBoundary(
              key: key,
              child: SizedBox(width: 180, height: 360, child: child))),
    );

void main() {
  tearDown(() {
    handDrawnBackgroundNotifier.value = HandDrawnBackground.none;
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    AppTheme.setMode(ThemeMode.light);
    CourseStorage.backgroundColorCache = null;
    CourseStorage.gradientEndCache = null;
    CourseStorage.backgroundImageCache = '';
    CourseStorage.bgGradientCache = true;
    CourseStorage.bgGradientStyleCache = 'vertical';
    CourseStorage.bgGradientStrengthCache = .78;
  });

  for (final dark in [false, true]) {
    final mode = dark ? '夜间' : '日间';
    setTheme(AppDesignStyle style) {
      AppTheme.setDesignStyle(style);
      AppTheme.setMode(dark ? ThemeMode.dark : ThemeMode.light);
    }

    for (final pair in [
      ('雾蓝', 0xffe8e8f4, 0xffbecee5),
      ('晴空', CourseStorage.skyTop, CourseStorage.skyBottom),
    ]) {
      testWidgets('$mode ${pair.$1}的首尾颜色和日期文字对比度', (tester) async {
        setTheme(AppDesignStyle.classic);
        final key = GlobalKey();
        CourseStorage.backgroundColorCache = pair.$2;
        CourseStorage.gradientEndCache = pair.$3;
        CourseStorage.bgGradientStrengthCache = 1;
        await tester.pumpWidget(_scene(
            key, dark, const CourseBackground(child: SizedBox.expand())));
        final sample = await _capture(tester, key);
        final ink = courseBackgroundInk(key.currentContext!)!;
        for (var y = 0; y < 360; y += 9) {
          expect(_contrast(ink, sample(90, y)), greaterThan(4.5));
        }
        expect(sample(90, 0), isNot(sample(90, 359)));
        if (!dark) {
          expect(sample(90, 0).toARGB32(), pair.$2);
          expect(sample(90, 359).toARGB32(), pair.$3);
        } else {
          expect(sample(90, 0).computeLuminance(), lessThan(.1));
        }
      });
    }

    testWidgets('经典$mode 纸纹只改变卡片外的背景，切换选项时保留列表位置', (tester) async {
      setTheme(AppDesignStyle.classic);
      final key = GlobalKey();
      final scroll = ScrollController(initialScrollOffset: 30);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_scene(
          key,
          dark,
          StyledPageScaffold(
            body: ListView(
              controller: scroll,
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 100),
              children: const [
                AppCard(radius: 14, child: SizedBox(height: 190)),
                SizedBox(height: 300),
              ],
            ),
          )));
      final before = await _capture(tester, key);
      for (final pattern
          in HandDrawnBackground.values.where((p) => p.isHandDrawn)) {
        handDrawnBackgroundNotifier.value = pattern;
        await tester.pump();
        final after = await _capture(tester, key);
        var changes = 0;
        for (var y = 0; y < 60; y++) {
          for (var x = 0; x < 180; x++) {
            if (before(x, y) != after(x, y)) changes++;
          }
        }
        expect(changes, greaterThan(0), reason: pattern.id);
        for (var y = 100; y < 230; y += 2) {
          for (var x = 40; x < 140; x += 2) {
            if (before(x, y) != after(x, y)) {
              fail('纸纹 ${pattern.id} 覆盖了卡片 ($x,$y)');
            }
          }
        }
        expect(scroll.offset, 30);
      }
    });

    testWidgets('海报风格$mode 选中标签与底色一起反转', (tester) async {
      setTheme(AppDesignStyle.stompboxGig);
      final key = GlobalKey();
      await tester.pumpWidget(_scene(
          key,
          dark,
          Material(
            child: Center(
              child: ChoiceChip(
                label: const Text('纵向'),
                selected: true,
                onSelected: (_) {},
              ),
            ),
          )));
      final text = tester.widget<RichText>(find.byType(RichText));
      final ink = text.text.style!.color!;
      final fill = AppTheme.tokensFor(dark).ctaFill;
      final pixels = await _capture(tester, key);
      expect(pixels(90, 168), fill);
      expect(_contrast(ink, fill), greaterThanOrEqualTo(4.5));
    });

    testWidgets('$mode 其他风格和课表独立底色隔离手绘背景', (tester) async {
      handDrawnBackgroundNotifier.value = HandDrawnBackground.grid;
      final key = GlobalKey();
      for (final style in AppDesignStyle.values) {
        setTheme(style);
        CourseStorage.backgroundColorCache = null;
        await tester.pumpWidget(_scene(
            key, dark, const CourseBackground(child: SizedBox.expand())));
        expect(find.byType(HandDrawnBackgroundLayer),
            style.isClassic ? findsOneWidget : findsNothing);
        CourseStorage.backgroundColorCache = 0xffc6ddf7;
        await tester.pumpWidget(_scene(key, dark,
            CourseBackground(child: SizedBox(key: ValueKey(style)))));
        expect(find.byType(HandDrawnBackgroundLayer), findsNothing);
        expect(find.byType(CourseColorCanvas), findsOneWidget);
      }
    });

    for (final style in AppDesignStyle.values) {
      testWidgets('${style.id} $mode 渐变方向、强度、透明度与日期对比', (tester) async {
        setTheme(style);
        final key = GlobalKey();
        Future<_Pixel> paint(String name, int color,
            {double strength = 1}) async {
          CourseStorage.backgroundColorCache = color;
          CourseStorage.bgGradientStyleCache = name;
          CourseStorage.bgGradientStrengthCache = strength;
          await tester.pumpWidget(_scene(
              key,
              dark,
              CourseBackground(
                  child: SizedBox.expand(
                      key: ValueKey((name, color, strength))))));
          final image = await _capture(tester, key);
          final context = key.currentContext!;
          final ink = courseBackgroundInk(context)!;
          for (final x in [4, 38, 88, 131, 174]) {
            for (final y in [3, 40, 78, 178, 265, 320, 356]) {
              expect(_contrast(ink, image(x, y)), greaterThanOrEqualTo(4.5),
                  reason:
                      '$name ${color.toRadixString(16)} ($x, $y) ${image(x, y)}');
            }
          }
          expect(CourseStorage.backgroundColorCache, color);
          return image;
        }

        const blue = 0xffc6ddf7;
        final flat = await paint('glow', blue, strength: 0);
        expect(flat(1, 1), flat(178, 359));
        expect(flat(60, 80).computeLuminance(),
            dark ? lessThan(.12) : greaterThan(.55));
        if (!dark) expect(flat(60, 80), const Color(blue));
        final vertical = await paint('vertical', blue);
        expect(vertical(12, 60), vertical(168, 60));
        expect(vertical(90, 6).computeLuminance(),
            greaterThan(vertical(90, 350).computeLuminance()));
        final diagonal = await paint('diagonal', blue);
        expect(diagonal(4, 300), isNot(diagonal(170, 300)));
        final glow = await paint('glow', blue);
        expect(glow(38, 78), isNot(glow(172, 78)));
        expect(glow(8, 334), isNot(glow(172, 334)));
        for (final color in [
          0xff777777,
          0xff7452e9,
          0xff255e76,
          0xff267665,
          0x80424bdb,
          0xffec93dc
        ]) {
          await paint('glow', color);
        }
        CourseStorage.bgGradientCache = false;
        final disabled = await paint('vertical', blue);
        expect(disabled(168, 338), flat(168, 338));
      });
    }
  }
}
