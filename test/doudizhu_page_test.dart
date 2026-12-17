import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/service_group.dart';
import 'package:xiyuan_pocket/pages/tools/doudizhu_page.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/tool_navigator.dart';

void main() {
  test('五子棋与斗地主进入休闲娱乐，好友斗地主可离线打开', () {
    final games =
        mainServices.where((tool) => tool.group == ServiceGroup.recreation);
    expect(games.map((tool) => tool.id), ['gomoku', 'doudizhu']);
    expect(ServiceGroup.titleOf(ServiceGroup.recreation), '休闲娱乐');
    expect(ToolNavigator.loginRequired, isNot(contains('doudizhu')));
  });

  testWidgets('断网时可直接与两台电脑开局，并可退出回大厅', (tester) async {
    SharedPreferences.setMockInitialValues({'user_remember_password': false});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: const DoudizhuPage(),
      ));
      await tester.pumpAndSettle();
       await tester.tap(find.text('知道了'));
       await tester.pumpAndSettle();
       expect(find.text('创建房间'), findsNothing);
      await tester.tap(find.text('单人模式'));
      await tester.pumpAndSettle();
      expect(find.text('电脑 1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('我的手牌'), findsNothing);
      await tester.tap(find.text('开始游戏'));
      tester.view.physicalSize = const Size(640, 320);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('正在发牌'), findsOneWidget);
      expect(
          tester
              .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '不叫'))
              .onPressed,
          isNull);
      await tester.pumpAndSettle();
      expect(find.text('电脑 1'), findsOneWidget);
      expect(find.text('电脑 2'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1450));
      expect(find.textContaining('我的手牌'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        if (find.text('轮到你叫分').evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 650));
      }
      if (find.text('轮到你叫分').evaluate().isNotEmpty) {
        await tester.tap(find.text('叫 3 分'));
        await tester.pumpAndSettle();
        expect(find.text('轮到你领出'), findsOneWidget);
      } else {
        expect(find.text('底牌'), findsOneWidget);
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('对局中离开会结束本局。'), findsOneWidget);
      await tester.tap(find.text('确认离开'));
      await tester.pumpAndSettle();
      expect(find.text('多人联机'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => throw http.ClientException('offline')));
  });

  testWidgets('小屏深色大厅直接进入官方房间，不弹输入框', (tester) async {
    SharedPreferences.setMockInitialValues({
      'user_username': 'test-user',
      'user_remember_password': false,
      'doudizhu_player_number': 3141,
    });
    const secure =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        secure, (call) async => call.method == 'read' ? 'test-device' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(secure, null));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    final orientations = <List<dynamic>>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        orientations.add(call.arguments as List<dynamic>);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var finished = false;
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url.path);
      expect(request.headers['Authorization'], 'Device test-device');
      if (request.method == 'GET' && request.url.path.endsWith('/rooms')) {
        return http.Response(
            jsonEncode({
              'rooms': [
                {
                  'code': 'OFFICIAL',
                  'official': true,
                  'hostName': '',
                  'phase': 'lobby',
                  'players': 0,
                  'joined': false,
                  'canJoin': true,
                },
              ],
            }),
            200);
      }
      if (request.url.path.endsWith('/OFFICIAL') ||
          request.url.path.endsWith('/play')) {
        if (request.method == 'POST') {
          expect(jsonDecode(request.body)['cards'], unorderedEquals([4, 5]));
          finished = true;
        }
        return http.Response(
            jsonEncode({
              'room': {
                'version': finished ? 3 : 2,
                'phase': finished ? 'finished' : 'playing',
                'you': 0,
                'turn': finished ? null : 0,
                'deal': 1,
                'bid': 2,
                'multiplier': finished ? 2 : 1,
                'landlord': 0,
                'winner': finished ? 0 : null,
                'hand': finished ? [] : [2, 4, 5, 6, 8],
                'bottom': [2, 5, 14],
                'trick': [],
                'scores': finished ? [8, -4, -4] : null,
                'spring': finished ? 'spring' : null,
                'players': [
                  for (final name in ['玩家 3141', '上家', '下家'])
                    {
                      'name': name,
                      'ready': true,
                      'remaining': 1,
                      'online': true
                    },
                ],
              }
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      expect(request.url.path, endsWith('/OFFICIAL/join'));
      final name = (jsonDecode(request.body) as Map)['name'];
      expect(name, '玩家 3141');
      return http.Response(
          jsonEncode({
            'code': 'OFFICIAL',
            'room': {
              'version': 1,
              'phase': 'lobby',
              'you': 0,
              'deal': 0,
              'bid': 0,
              'multiplier': 1,
              'hand': [],
              'trick': [],
              'bottom': [],
              'players': [
                {'name': name, 'ready': true, 'remaining': 0, 'online': true},
                null,
                null,
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: const DoudizhuPage(),
      ));
      expect(requests, isEmpty);
      await tester.tap(find.text('多人联机'));
      await tester.pumpAndSettle();
      expect(find.text('服务器在线'), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (find.text('官方公开房间').evaluate().isNotEmpty) break;
      }
      expect(find.text('创建房间'), findsOneWidget);
      await tester.tap(find.text('官方公开房间'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(find.text('等待三人入座'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('复制房间码'), findsNothing);
      expect(requests,
          ['/api/v1/doudizhu/rooms', '/api/v1/doudizhu/rooms/OFFICIAL/join']);
      expect(orientations, isEmpty);
      tester.view.physicalSize = const Size(640, 320);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();
      expect(orientations.single, contains('DeviceOrientation.landscapeLeft'));
      expect(find.text('轮到你领出'), findsOneWidget);
      Offset cardPoint(String label) =>
          tester.getTopLeft(find.bySemanticsLabel(label)) + const Offset(4, 32);
      final first = cardPoint('4♣');
      final last = cardPoint('4♠');
      final gesture = await tester.startGesture(first);
      await gesture.moveBy(const Offset(22, 0));
      await gesture.moveTo(last);
      await tester.pumpAndSettle();
      expect(find.textContaining('已选 3 张'), findsOneWidget);
      await gesture.moveTo(cardPoint('4♥'));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.textContaining('已选 2 张'), findsOneWidget);
      final remove = await tester.startGesture(cardPoint('4♥'));
      await remove.moveBy(const Offset(-22, 0));
      await remove.moveTo(cardPoint('4♣'));
      await remove.up();
      await tester.pumpAndSettle();
      expect(find.text('滑动选牌'), findsOneWidget);
      await tester.tapAt(cardPoint('4♠'));
      await tester.tapAt(cardPoint('4♥'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('出牌'));
      await tester.pumpAndSettle();
      expect(find.text('玩家 3141  +8'), findsOneWidget);
      expect(find.text('上家  -4'), findsOneWidget);
      expect(find.text('下家  -4'), findsOneWidget);
      expect(find.text('春天'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(orientations.last, contains('DeviceOrientation.portraitUp'));
    }, () => client);
  });
  testWidgets('客人同时准备会按最新状态重试，已生效的取消准备不会反向切换', (tester) async {
    SharedPreferences.setMockInitialValues(
        {'user_username': 'guest', 'user_remember_password': false});
    const channel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (call) async => call.method == 'read' ? 'test-device' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var version = 3;
    var ready = false;
    var actions = 0;
    final appliedVersions = <int>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      http.Response reply(Map<String, dynamic> data, [int status = 200]) =>
          http.Response(jsonEncode(data), status,
              headers: {'content-type': 'application/json; charset=utf-8'});
      if (path.endsWith('/rooms')) {
        return reply({
          'rooms': [
            {
              'code': 'OFFICIAL',
              'official': true,
              'hostName': '房主',
              'phase': 'lobby',
              'players': 2,
              'joined': false,
              'canJoin': true
            },
          ]
        });
      }
      if (path.endsWith('/ready')) {
        actions++;
        appliedVersions.add(jsonDecode(request.body)['version'] as int);
        version++;
        if (actions == 1 || actions == 3) {
          // The third response models an intent already fulfilled by another session.
          if (actions == 3) ready = false;
          return reply({
            'error': {'code': 'stale'}
          }, 409);
        }
        ready = true;
      }
      return reply({
        'code': 'OFFICIAL',
        'room': {
          'version': version,
          'phase': 'lobby',
          'you': 1,
          'deal': 0,
          'bid': 0,
          'multiplier': 1,
          'hand': [],
          'trick': [],
          'bottom': [],
          'players': [
            for (var seat = 0; seat < 3; seat++)
              {
                'name': '玩家 $seat',
                'ready': seat == 0 ||
                    (seat == 2 && version > 3) ||
                    (seat == 1 && ready),
                'online': true,
                'remaining': 0
              },
          ],
        }
      });
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: DoudizhuPage()));
      await tester.tap(find.text('多人联机'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('官方公开房间'));
      await tester.pumpAndSettle();
      expect(find.text('开始游戏'), findsNothing);
      await tester.tap(find.text('准备'));
      await tester.pumpAndSettle();
      expect(find.text('等待房主开始发牌'), findsOneWidget);
      expect(appliedVersions, [3, 4]);
      await tester.tap(find.text('取消准备'));
      await tester.pumpAndSettle();
      expect(find.text('准备'), findsOneWidget);
      expect(appliedVersions, [3, 4, 5]);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });
}
