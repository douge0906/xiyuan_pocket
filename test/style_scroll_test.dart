import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/home/home_widgets.dart';
import 'package:xiyuan_pocket/pages/message/message_cards.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/widgets/service_tile.dart';
import 'package:xiyuan_pocket/widgets/liquid_chrome.dart';
import 'package:xiyuan_pocket/widgets/liquid_glass.dart';
import 'package:xiyuan_pocket/widgets/native_atmosphere_cache.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/app_card.dart';
import 'package:xiyuan_pocket/widgets/course_background.dart';
import 'package:xiyuan_pocket/widgets/course_day_header.dart';
import 'package:xiyuan_pocket/widgets/style_chrome.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

/// 等待 Native 氛围底图与预模糊图在测试引擎中就绪：
/// 采样前让缓存稳定，避免把“实时回退 → 缓存实现”的切换误判为滚动掉色。
Future<void> _settleNativeAtmosphereCaches(WidgetTester tester) async {
  var quiet = 0;
  for (var i = 0; i < 50 && quiet < 2; i++) {
    final scopes = find.byType(NativeAtmosphereScope);
    if (scopes.evaluate().isEmpty) break;
    final assets = tester.widget<NativeAtmosphereScope>(scopes.first).assets;
    if (assets.hasPendingRenders) {
      quiet = 0;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump();
    } else {
      quiet++;
      await tester.pumpAndSettle();
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    AppTheme.setNativeFinish(NativeFinish.chrome);
    AppTheme.setMode(ThemeMode.light);
    AppTheme.setDesignStyle(AppDesignStyle.classic);
    CourseStorage.backgroundColorCache = null;
  });

  testWidgets('Native 液态玻璃↔铬运行时切换不重建页面子树', (tester) async {
    AppTheme.setDesignStyle(AppDesignStyle.native);
    AppTheme.setMode(ThemeMode.light);
    AppTheme.setNativeFinish(NativeFinish.glass);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ValueListenableBuilder<NativeFinish>(
        valueListenable: AppTheme.nativeFinishNotifier,
        builder: (context, finish, _) => Scaffold(
          body: StyleAtmosphereBackdrop(
            scenic: true,
            child: const _ToggleProbe(),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('persist-probe')));
    await tester.pump();
    expect(find.text('taps=1'), findsOneWidget);
    AppTheme.setNativeFinish(NativeFinish.chrome);
    await tester.pumpAndSettle();
    expect(find.text('taps=1'), findsOneWidget);
    AppTheme.setNativeFinish(NativeFinish.glass);
    await tester.pumpAndSettle();
    expect(find.text('taps=1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (style, glass) in [
    for (final style in AppDesignStyle.values.where((s) => !s.isClassic))
      (style, false),
    (AppDesignStyle.native, true)
  ]) {
    for (final dark in [false, true]) {
      final label =
          '${glass ? 'Glass ' : ''}${style.id} ${dark ? '夜间' : '日间'}';
      void theme() {
        AppTheme.setNativeFinish(
            glass ? NativeFinish.glass : NativeFinish.chrome);
        AppTheme.setDesignStyle(style);
        AppTheme.setMode(dark ? ThemeMode.dark : ThemeMode.light);
      }

      test('$label 按钮、正文、操作文字和辅助文字有足够对比度', () {
        theme();
        final t = AppTheme.tokensFor(dark);
        expect(t.solidSurface.a, 1);
        for (final c in [t.ink, t.actionInk, t.inkSecondary, t.hintInk]) {
          expect(contrast(c, t.solidSurface), greaterThanOrEqualTo(4.5),
              reason: '$c on ${t.solidSurface}');
        }
        expect(contrast(t.buttonInk, t.ctaFill), greaterThanOrEqualTo(4.5));
      });

      testWidgets('$label 多次滚动、回收及反向滚动，卡片内部不变黑', (tester) async {
        theme();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 540);
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: RepaintBoundary(
                key: key,
                child: Scaffold(
                    body: StyleAtmosphereBackdrop(
                        child: ListView.builder(
                  itemCount: 100,
                  controller: controller,
                  itemExtent: 108,
                  padding: EdgeInsets.zero,
                  itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      child: AppCard(
                          radius: 20,
                          isHero: i % 5 == 0,
                          patchIndex: i,
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(' $i')))),
                ))))));
        await _settleNativeAtmosphereCaches(tester);
        Future<List<int>> sample() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final pixels = await tester.runAsync(() async {
            final img = await boundary.toImage();
            try {
              final data =
                  await img.toByteData(format: ui.ImageByteFormat.rawRgba);
              return data!.buffer.asUint8List();
            } finally {
              img.dispose();
            }
          });
          final channelValues = <int>[];
          for (var row = 0; row < 5; row++) {
            for (final x in [96, 156, 225]) {
              final pos = 4 * ((row * 108 + 50) * 320 + x);
              final rgb = pixels!.sublist(pos, pos + 3);
              expect(rgb.reduce(math.max), greaterThan(12),
                  reason: 'row=$row offset=${controller.offset} x=$x');
              expect(pixels[pos + 3], 255);
              channelValues.addAll(rgb);
            }
          }
          return channelValues;
        }

        final first = await sample();
        for (final offset in [540.0, 2160.0, 5940.0, 1080.0, 0.0]) {
          controller.animateTo(offset,
              duration: const Duration(milliseconds: 160),
              curve: Curves.linear);
          // 滑动中间的帧也需要可读，不能只在回弹结束后检查。
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          await sample();
          await tester.pumpAndSettle();
          final frame = await sample();
          if (offset == 0) expect(frame, orderedEquals(first));
          if (glass) {
            // 原生液态玻璃页面：常规卡片由预模糊底图的缓存透镜绘制。
            expect(find.byType(LiquidGlassCachedLens), findsWidgets);
          } else {
            expect(find.byType(LiquidGlassCachedLens), findsNothing);
            expect(find.byType(BackdropFilter),
                style == AppDesignStyle.native ? findsWidgets : findsNothing);
          }
          expect(tester.takeException(), isNull);
        }
        await tester.fling(find.byType(ListView), const Offset(0, -380), 2700);
        await tester.pumpAndSettle();
        await tester.fling(find.byType(ListView), const Offset(0, 410), 3400);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      if (style == AppDesignStyle.native) {
        testWidgets('$label 服务、消息、两种待办都保留玻璃与点击', (tester) async {
          theme();
          final date = DateTime(2026, 12, 13);
          var taps = 0;
          await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: Scaffold(
                body: StyleAtmosphereBackdrop(
                    child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ServiceTile(tool: mainServices.first, onTap: () => taps++),
                MessageCard(
                    message: const Message(
                        id: '1',
                        sourceId: 'school',
                        title: 'notice',
                        date: '12-13',
                        url: ''),
                    onTap: () => taps++),
                for (final compact in [false, true])
                  TodoTimelineItem(
                    date: date,
                    todo: Todo(
                        id: 'todo-$compact',
                        title: 'task-$compact',
                        date: date),
                    isFirst: !compact,
                    isLast: compact,
                    compact: compact,
                    onToggle: () => taps++,
                    onEdit: () {},
                    onDelete: () {},
                  ),
              ],
            ))),
          ));
          await _settleNativeAtmosphereCaches(tester);
          expect(find.byType(glass ? LiquidGlassSurface : LiquidChromeSurface),
              findsNWidgets(4));
          if (glass) {
            expect(find.byType(LiquidGlassCachedLens), findsNWidgets(4));
          } else {
            expect(find.byType(BackdropFilter), findsNWidgets(4));
          }
          for (final target in [
            glass
                ? find.byType(ServiceTile)
                : find
                    .descendant(
                        of: find.byType(ServiceTile),
                        matching: find.byType(InkWell))
                    .first,
            find.text('notice'),
            find.text('task-false'),
            find.text('task-true')
          ]) {
            await tester.tap(target);
            await tester.pumpAndSettle();
          }
          expect(taps, 4);
          expect(tester.takeException(), isNull);
        });

        for (final hero in [false, true]) {
          testWidgets('$label 玻璃透出实时背景并柔化分界线 hero=$hero', (tester) async {
            theme();
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(320, 180);
            addTearDown(tester.view.reset);
            final key = GlobalKey();
            final swap = ValueNotifier(false);
            addTearDown(swap.dispose);
            await tester.pumpWidget(MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: RepaintBoundary(
                  key: key,
                  child: Stack(fit: StackFit.expand, children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: swap,
                      builder: (_, reverse, __) => Row(
                        children: [
                          for (final c in reverse
                              ? [Colors.blue, Colors.red]
                              : [Colors.red, Colors.blue])
                            Expanded(
                                child: ColoredBox(
                                    color: c, child: const SizedBox.expand())),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: AppCard(
                          radius: 22,
                          isHero: hero,
                          child: const SizedBox.expand()),
                    ),
                  ])),
            ));
            Future<List<int>> sampleRed() async {
              final boundary = key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final values = await tester.runAsync(() async {
                final img = await boundary.toImage();
                try {
                  final data =
                      await img.toByteData(format: ui.ImageByteFormat.rawRgba);
                  return [
                    for (final x in [60, 159, 160, 260])
                      data!.getUint8(4 * (320 * 90 + x))
                  ];
                } finally {
                  img.dispose();
                }
              });
              return values!;
            }

            final colors = await sampleRed();
            expect(colors.first - colors.last, greaterThan(40));
            expect((colors[1] - colors[2]).abs(),
                lessThan((colors.first - colors.last) / 2),
                reason: '背景应该通过磨砂层，不能直接露出锐利分界线');
            swap.value = true;
            await tester.pump();
            final changed = await sampleRed();
            expect(changed.last - changed.first, greaterThan(40));
          });
        }
      }

      testWidgets('$label 课表背景不写回，周次弹窗跟随明暗', (tester) async {
        theme();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        CourseStorage.backgroundColorCache = 0xffc6ddf7;
        await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(1.35)),
                child: child!),
            home: Scaffold(
                body: CourseBackground(
                    child: CourseDayHeader(
              selectedWeek: 2,
              todayWeekday: 3,
              semesterStart: DateTime(2026, 9, 7),
              isDark: dark,
              onSemesterStartChanged: (_) {},
              onWeekChanged: (_) {},
            )))));
        final context = tester.element(find.byType(CourseDayHeader));
        final bg =
            CourseBackground.displayColor(context, const Color(0xffc6ddf7));
        expect(bg.computeLuminance() < .18, dark);
        expect(contrast(courseBackgroundInk(context)!, bg), greaterThan(4.5));
        await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).first);
        await tester.pumpAndSettle();
        final dialog = tester.widget<Dialog>(find.byType(Dialog));
        expect(dialog.backgroundColor, context.surfaceColor);
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(CourseStorage.backgroundColorCache, 0xffc6ddf7);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _ToggleProbe extends StatefulWidget {
  const _ToggleProbe();

  @override
  State<_ToggleProbe> createState() => _ToggleProbeState();
}

class _ToggleProbeState extends State<_ToggleProbe> {
  int taps = 0;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: TextButton(
        key: const ValueKey('persist-probe'),
        onPressed: () => setState(() => taps++),
        child: Text('taps=$taps'),
      ),
    );
  }
}
