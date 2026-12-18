import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/pages/tools/campus_assets.dart';
import 'package:xiyuan_pocket/pages/tools/campus_map_page.dart';
import 'package:xiyuan_pocket/pages/tools/campus_map_loading.dart';

void main() {
  testWidgets('地图动效跟随系统减少动画设置，并支持短屏手动重载', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 220);
    addTearDown(tester.view.reset);
    var retries = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: CampusMapLoading(slow: true, retry: () => retries++),
    ))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('重新加载'));
    await tester.pump();
    await tester.tap(find.text('重新加载'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  test('教学楼前缀不会吃掉教室号，多个地点不猜教室', () {
    expect(CampusMapPage.classroomTarget('C3敏学楼104'), '敏学楼104');
    expect(CampusMapPage.classroomTarget('C1 勤学楼 406 教室'), '勤学楼406');
    expect(CampusMapPage.classroomTarget('B2-思贤-301室'), '思贤楼301');
    expect(CampusMapPage.classroomTarget('C3敏学楼104 / 105'), '敏学楼');
    expect(CampusMapPage.classroomTarget('C3敏学楼104、C1勤学楼406'), isNull);
    expect(CampusMapPage.classroomTarget('线上'), isNull);
  });

  test('导航原文件受二进制保护，只打包新地图与宿主脚本', () {
    final manifest = File('pubspec.yaml').readAsStringSync();
    for (final path in [CampusAssets.navigation, CampusAssets.host]) {
      expect(manifest, contains(' - $path'));
      expect(File(path).lengthSync(), greaterThan(0));
    }
    expect(manifest, isNot(contains('campus3d.html')));
    expect(File('assets/map/.gitattributes').readAsStringSync(),
        contains('campus-navigation.html binary'));
    final header = String.fromCharCodes(
        File(CampusAssets.navigation).readAsBytesSync().take(512));
    expect(header, contains('windows-1252'));
    final android =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(android, contains('ACCESS_FINE_LOCATION'));
    expect(android, contains('ACCESS_COARSE_LOCATION'));
    expect(android, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
  });

  testWidgets('慢设备等待超过 25 秒仍保留原地图，收到就绪通知后自动展示', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var starts = 0;
    var id = -1;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        id = call.arguments['id'] as int;
        final channel = MethodChannel('wxxy/campus_navigation/$id');
        messenger.setMockMethodCallHandler(channel, (method) async {
          if (method.method == 'start') starts++;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        expect(call.arguments['hybrid'], true);
        expect(call.arguments['viewType'], 'wxxy/campus_navigation');
        return null;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views, null));
    await tester.pumpWidget(const MaterialApp(home: CampusMapPage()));
    await tester.pump();
    expect(find.byType(CampusMapLoading), findsOneWidget);
    expect(find.text('正在加载校园地图'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 32));
    expect(starts, 1);
    expect(find.byType(AndroidViewSurface), findsOneWidget);
    expect(find.text('重新加载'), findsOneWidget);
    expect(find.byType(CampusMapFailure), findsNothing);
    await messenger.handlePlatformMessage(
        'wxxy/campus_navigation/$id',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('ready')),
        null);
    await tester.pump();
    expect(find.byType(CampusMapLoading), findsNothing);
    expect(find.byType(AndroidViewSurface), findsOneWidget);
    expect(starts, 1);
    // 已经显示后渲染进程退出，重试仍然只启动相同的新地图。
    final oldId = id;
    Future<void> report(int source, String event) async {
      await messenger.handlePlatformMessage(
          'wxxy/campus_navigation/$source',
          const StandardMethodCodec().encodeMethodCall(MethodCall(event)),
          null);
      await tester.pump();
    }

    await report(oldId, 'failed');
    expect(find.text('经典地图'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    expect(starts, 2);
    expect(id, isNot(oldId));
    await report(oldId, 'ready');
    expect(find.byType(CampusMapLoading), findsOneWidget);
    await report(id, 'ready');
    expect(find.byType(CampusMapLoading), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
