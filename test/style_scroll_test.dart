import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/home/home_widgets.dart';
import 'package:xiyuan_pocket/pages/message/message_cards.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/widgets/service_tile.dart';
import 'package:xiyuan_pocket/widgets/service_entry.dart';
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
      final label = '${glass ? 'Glass ' : ''}${style.id} ${dark ? '夜间' : '日间'}';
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
          final rootKey = GlobalKey();
          await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: Scaffold(
                body: RepaintBoundary(
                    key: rootKey,
                    child: StyleAtmosphereBackdrop(
                        child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        ServiceTile(
                            tool: mainServices.first, onTap: () => taps++),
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
                    )))),
          ));
          await _settleNativeAtmosphereCaches(tester);
          expect(find.byType(glass ? LiquidGlassSurface : LiquidChromeSurface),
              findsNWidgets(4));
          if (glass) {
            expect(find.byType(LiquidGlassCachedLens), findsNWidgets(4));
          } else {
            // Native 液态铬在静态铬氛围页内同样由预模糊底图采样绘制铬面。
            expect(find.byType(NativeAtmosphereSampleBox), findsNWidgets(4));
          }
          // 原生铬服务卡用原始指针判定点击：拖滑取消不能误触，按压缩放要复原。
          if (!glass) {
            final tile = find.byType(ServiceTile);
            Finder tileScale() =>
                find.descendant(of: tile, matching: find.byType(Transform));
            final drag = await tester.startGesture(tester.getCenter(tile));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));
            Future<List<int>> pixelAt(Offset global) async {
              final values = await tester.runAsync(() async {
                final boundary = rootKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
                final image = await boundary.toImage(pixelRatio: 1);
                try {
                  final local = boundary.globalToLocal(global);
                  final data = await image.toByteData(
                      format: ui.ImageByteFormat.rawRgba);
                  final i =
                      4 * (local.dy.round() * image.width + local.dx.round());
                  return [
                    data!.getUint8(i),
                    data.getUint8(i + 1),
                    data.getUint8(i + 2)
                  ];
                } finally {
                  image.dispose();
                }
              });
              return values!;
            }

            expect(
                tester
                    .widget<Transform>(tileScale().first)
                    .transform
                    .entry(0, 0),
                closeTo(1.0, 1e-6),
                reason: '快速拖滑在触摸超时前起手，不应留下按压反馈');
            await drag.moveBy(const Offset(0, -90));
            await tester.pump(const Duration(milliseconds: 120));
            await drag.up();
            await tester.pumpAndSettle();
            expect(taps, 0, reason: '拖滑取消不得触发服务卡点击');
            expect(
                tester
                    .widget<Transform>(tileScale().first)
                    .transform
                    .entry(0, 0),
                closeTo(1.0, 1e-3));
            // 长按超过 kPressTimeout 后拖走：原版水波纹与缩放都出现，再完整撤销。
            final resting = await pixelAt(tester.getCenter(tile));
            final hold = await tester.startGesture(tester.getCenter(tile));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 150));
            await tester.pump(const Duration(milliseconds: 50));
            // InkSparkle 的片元程序首次使用需异步编译，完成后再推几帧水波纹。
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 200)));
            await tester.pump(const Duration(milliseconds: 40));
            final highlighted = await pixelAt(tester.getCenter(tile));
            expect(highlighted, isNot(equals(resting)),
                reason: '卡片中心在缩放下不动，像素变化只能来自可见的按压水波纹/高亮');
            expect(
                tester
                    .widget<Transform>(tileScale().first)
                    .transform
                    .entry(0, 0),
                lessThan(0.999));
            await hold.moveBy(const Offset(0, -90));
            await tester.pump(const Duration(milliseconds: 80));
            await hold.up();
            await tester.pumpAndSettle();
            expect(taps, 0);
            expect(
                tester
                    .widget<Transform>(tileScale().first)
                    .transform
                    .entry(0, 0),
                closeTo(1.0, 1e-3));
          }
          for (final target in [
            find.byType(ServiceTile),
            find.text('notice'),
            find.text('task-false'),
            find.text('task-true')
          ]) {
            await tester.tap(target);
            await tester.pumpAndSettle();
          }
          expect(taps, 4);
          if (!glass) {
            // 活动水波纹期间直接切换/移除页面也不能留下悬空 Ticker。
            final active = await tester
                .startGesture(tester.getCenter(find.byType(ServiceTile)));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 150));
            await tester.pump(const Duration(milliseconds: 50));
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 700));
            await active.cancel();
          }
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

        testWidgets('$label 缓存玻璃采样保留卡片阴影底合成，不额外提亮', (tester) async {
          if (!glass) return;
          theme();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(320, 180);
          addTearDown(tester.view.reset);
          final key = GlobalKey();
          final withShadow = ValueNotifier(true);
          final useCache = ValueNotifier(true);
          addTearDown(withShadow.dispose);
          addTearDown(useCache.dispose);
          await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: RepaintBoundary(
              key: key,
              child: StyleAtmosphereBackdrop(
                scenic: false,
                child: ValueListenableBuilder<bool>(
                  valueListenable: withShadow,
                  builder: (context, shadow, _) => ValueListenableBuilder<bool>(
                    valueListenable: useCache,
                    builder: (context, cache, _) => Center(
                      child: SizedBox(
                        width: 220,
                        height: 100,
                        child: LiquidGlassSurface(
                          variant: LiquidGlassVariant.regular,
                          borderRadius: 22,
                          preferAtmosphereCache: cache,
                          shadows: shadow ? null : const [],
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ));
          await _settleNativeAtmosphereCaches(tester);
          Future<double> centerLuminance() async {
            final value = await tester.runAsync(() async {
              final boundary = key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage();
              try {
                final data =
                    await img.toByteData(format: ui.ImageByteFormat.rawRgba);
                const offset = 4 * (90 * 320 + 160);
                return [0, 1, 2]
                        .map((c) => data!.getUint8(offset + c))
                        .reduce((a, b) => a + b) /
                    3;
              } finally {
                img.dispose();
              }
            });
            return value!;
          }

          expect(find.byType(LiquidGlassCachedLens), findsOneWidget);
          final shadowed = await centerLuminance();
          withShadow.value = false;
          await tester.pump();
          await _settleNativeAtmosphereCaches(tester);
          final plain = await centerLuminance();
          expect(plain - shadowed, greaterThan(5),
              reason: '原版实时底图会采到卡片自身 BoxShadow；缓存版若漏采会明显更亮');
          withShadow.value = true;
          useCache.value = false;
          await tester.pump();
          await tester.pumpAndSettle();
          expect(find.byType(BackdropFilter), findsOneWidget);
          final realtime = await centerLuminance();
          expect(shadowed - realtime, closeTo(0.0, 3.0),
              reason:
                  '缓存透镜含阴影结果须与实时 BackdropFilter 原版一致 cached=$shadowed realtime=$realtime plain=$plain');
        });

        testWidgets('$label 分组服务格子拖滑取消不误触，轻点触发，长按收藏', (tester) async {
          if (style != AppDesignStyle.native) return;
          theme();
          var taps = 0;
          var longPresses = 0;
          await tester.pumpWidget(MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ServiceEntry(
                      tool: mainServices.first,
                      favorite: false,
                      onTap: () => taps++,
                      onLongPress: () => longPresses++,
                    ),
                  ),
                ),
              ),
            ),
          ));
          final cell = find.byType(ServiceEntry);
          final center = tester.getCenter(cell);
          final haptics = <MethodCall>[];
          tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'HapticFeedback.vibrate') haptics.add(call);
            return null;
          });
          addTearDown(() {
            tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null);
          });
          // 超时前快速拖滑：不得先创建水波纹/高亮动画（原 InkWell 会立即起
          // InkSparkle，导致整张分组卡逐帧重绘）。
          final quick = await tester.startGesture(center);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 20));
          expect(tester.binding.transientCallbackCount, 0,
              reason: '未到 kPressTimeout 且尚未点击，不应启动墨水动画');
          await quick.moveBy(const Offset(40, 0));
          await tester.pump();
          await quick.up();
          await tester.pumpAndSettle();
          expect(taps, 0);
          // 拖滑超 slop：按下超过 kPressTimeout 后也须立刻撤销，不触发点击。
          final drag = await tester.startGesture(center);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          await drag.moveBy(const Offset(40, 0));
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.binding.transientCallbackCount, 0,
              reason: '拖滑越过 slop 后须立刻撤销已经出现的按压反馈动画');
          await drag.up();
          await tester.pumpAndSettle();
          expect(taps, 0);
          expect(longPresses, 0);
          // 轻点：与 InkWell 同样在未到 press timeout 时触发一次点击。
          await tester.tap(cell);
          await tester.pumpAndSettle();
          expect(taps, 1);
          // 键盘焦点与 Enter 激活，鼠标指针样式由 FocusableActionDetector 恢复。
          Focus.of(tester.element(find.text(mainServices.first.name)))
              .requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(taps, 2);
          // 长按：只触发收藏切换，不再误触普通点击。
          final hold = await tester.startGesture(center);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 650));
          await hold.up();
          await tester.pumpAndSettle();
          expect(longPresses, 1);
          expect(taps, 2);
          expect(
              haptics.any((c) =>
                  c.method == 'HapticFeedback.vibrate' && c.arguments == null),
              isTrue,
              reason: '长按收藏必须保留系统长按触感');
          // 活动水波纹期间卸载页面也不能留下悬空 Material Ticker。
          final active = await tester.startGesture(center);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 700));
          await active.cancel();
          expect(tester.takeException(), isNull);
        });

        testWidgets('$label 课表自定义底色缓存按材质与配置签名隔离', (tester) async {
          theme();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(360, 640);
          addTearDown(tester.view.reset);
          addTearDown(() {
            CourseStorage.bgGradientCache = true;
            CourseStorage.gradientEndCache = null;
            CourseStorage.bgGradientStrengthCache = 0.78;
            CourseStorage.bgGradientStyleCache = 'vertical';
          });
          final material = glass
              ? NativeAtmosphereMaterial.glass
              : NativeAtmosphereMaterial.chrome;
          final cachedSurface = glass
              ? find.byType(LiquidGlassCachedLens)
              : find.byType(NativeAtmosphereSampleBox);
          final rootKey = GlobalKey();
          Widget build() => MaterialApp(
                theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
                home: RepaintBoundary(
                    key: rootKey,
                    child: Scaffold(
                      body: CourseBackground(
                        fallbackColor: const Color(0xFFFF0000),
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: AppCard(
                            radius: 22,
                            child: const SizedBox(
                              height: 110,
                              width: 220,
                              child: Text('课表缓存探针'),
                            ),
                          ),
                        ),
                      ),
                    )),
              );
          final seenAssets = <NativeAtmosphereAssets>{};
          Future<void> expectCachedConfig(String reason) async {
            await tester.pumpWidget(build());
            await _settleNativeAtmosphereCaches(tester);
            final scopes = find.byType(NativeAtmosphereScope);
            expect(scopes, findsOneWidget, reason: reason);
            final scope = tester.widget<NativeAtmosphereScope>(scopes);
            expect(scope.active, isTrue, reason: reason);
            expect(scope.material, material, reason: reason);
            expect(seenAssets.add(scope.assets), isTrue, reason: reason);
            expect(find.byType(BackdropFilter), findsNothing, reason: reason);
            expect(
              find.descendant(
                  of: find.byType(AppCard), matching: cachedSurface),
              findsOneWidget,
              reason: reason,
            );
          }

          // 默认氛围背景、自定义纯色、双色渐变和强度变化是四份不同底图。
          CourseStorage.backgroundColorCache = null;
          CourseStorage.gradientEndCache = null;
          await expectCachedConfig('默认氛围背景');
          // 回归：外层宿主绘制了氛围图，但 stack 内若仍保留不透明底色会把它整屏
          // 遮住；测试必须读最终像素，不能只检查缓存类型与引用。
          final rendered = await tester.runAsync(() async {
            final boundary = rootKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final data =
                  await image.toByteData(format: ui.ImageByteFormat.rawRgba);
              return [
                for (final (x, y) in [(8, 8), (180, 320), (350, 630)])
                  [
                    data!.getUint8(4 * (y * image.width + x)),
                    data.getUint8(4 * (y * image.width + x) + 1),
                    data.getUint8(4 * (y * image.width + x) + 2),
                  ]
              ];
            } finally {
              image.dispose();
            }
          });
          for (final pixel in rendered!) {
            expect(pixel[1] + pixel[2], greaterThan(10),
                reason: '原生默认氛围底图必须可见，不能被红色 fallback 盖住: $pixel');
          }

          CourseStorage.backgroundColorCache = 0xffc6ddf7;
          await expectCachedConfig('自定义纯色底图');

          CourseStorage.gradientEndCache = 0xffffe0b2;
          CourseStorage.bgGradientStrengthCache = 0.78;
          CourseStorage.bgGradientStyleCache = 'vertical';
          await expectCachedConfig('同底色的双色渐变');

          CourseStorage.bgGradientStrengthCache = 0.42;
          CourseStorage.bgGradientStyleCache = 'glow';
          await expectCachedConfig('渐变强度与样式变化');
          expect(tester.takeException(), isNull);
        });

        if (glass) {
          testWidgets('$label 玻璃按压有缩放与高光，释放后弹簧归零移除 Transform', (tester) async {
            theme();
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(360, 640);
            addTearDown(tester.view.reset);
            await tester.pumpWidget(MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: StyleAtmosphereBackdrop(
                  child: Center(
                    child: LiquidGlassInteractive(
                      builder: (context, pointerNorm, pressStrength) =>
                          LiquidGlassSurface(
                        variant: LiquidGlassVariant.clear,
                        borderRadius: 24,
                        padding: const EdgeInsets.all(16),
                        pointerNorm: pointerNorm,
                        pressStrength: pressStrength,
                        child: const Text('按压探针'),
                      ),
                    ),
                  ),
                ),
              ),
            ));
            await _settleNativeAtmosphereCaches(tester);
            final interactive = find.byType(LiquidGlassInteractive);
            final surface = find.byType(LiquidGlassSurface);
            Finder transformInShell() => find.descendant(
                of: interactive, matching: find.byType(Transform));

            expect(transformInShell(), findsNothing);
            expect(tester.widget<LiquidGlassSurface>(surface).pressStrength, 0);

            final gesture =
                await tester.startGesture(tester.getCenter(find.text('按压探针')));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));
            expect(tester.widget<LiquidGlassSurface>(surface).pressStrength,
                greaterThan(0));
            expect(transformInShell(), findsOneWidget);
            final pressed = tester.widget<Transform>(transformInShell());
            expect(pressed.transform.getMaxScaleOnAxis(), greaterThan(1.001));

            await gesture.cancel();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 1400));
            await tester.pump();
            expect(tester.widget<LiquidGlassSurface>(surface).pressStrength,
                lessThan(0.001));
            expect(transformInShell(), findsNothing,
                reason: '弹簧按容差停止后仍需精确归零，否则卡片永久带缩放合成层');
            expect(tester.takeException(), isNull);
          });
        } else {
          testWidgets('$label 液态铬金属按钮连续按压与拖动取消后归位', (tester) async {
            theme();
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(360, 640);
            addTearDown(tester.view.reset);
            var taps = 0;
            await tester.pumpWidget(MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: false),
                child: child!,
              ),
              home: Scaffold(
                body: TickerMode(
                    enabled: true,
                    child: StyleAtmosphereBackdrop(
                      child: Center(
                        child: LiquidChromeMetalButton(
                          tone: LiquidChromeMetalTone.solid,
                          onTap: () => taps++,
                          child: const Text('铬按压探针'),
                        ),
                      ),
                    )),
              ),
            ));
            await _settleNativeAtmosphereCaches(tester);
            final button = find.byType(LiquidChromeMetalButton);
            Finder pressScale() =>
                find.descendant(of: button, matching: find.byType(Transform));
            double scale() =>
                tester.widget<Transform>(pressScale()).transform.entry(0, 0);
            expect(scale(), closeTo(1.0, 1e-6));
            final center = tester.getCenter(find.text('铬按压探针'));
            for (var round = 0; round < 3; round++) {
              final gesture = await tester.startGesture(center);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 100));
              // GestureDetector 的 onTapDown 在 100ms 截止帧才触发；下一帧
              // Ticker 才实际推进按压收缩。
              await tester.pump(const Duration(milliseconds: 80));
              expect(scale(), lessThan(0.999), reason: '第 $round 次按下应收缩');
              if (round == 1) {
                await gesture.moveBy(const Offset(0, 180));
                await tester.pump(const Duration(milliseconds: 32));
              }
              await gesture.cancel();
              await tester.pump();
              for (var i = 0; i < 150; i++) {
                await tester.pump(const Duration(milliseconds: 16));
              }
              expect(scale(), closeTo(1.0, 1e-4),
                  reason: '取消/拖出后按钮必须回到静息缩放，不残留按压层');
            }
            expect(taps, 0, reason: '取消手势不能误触点击');
            final scope = tester.widget<NativeAtmosphereScope>(
                find.byType(NativeAtmosphereScope));
            expect(scope.active, isTrue);
            expect(scope.material, NativeAtmosphereMaterial.chrome);
            expect(tester.takeException(), isNull);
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
