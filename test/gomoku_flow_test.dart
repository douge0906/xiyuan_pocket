import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/gomoku.dart';
import 'package:xiyuan_pocket/pages/tools/gomoku_page.dart';
import 'package:xiyuan_pocket/pages/tools/gomoku_game_page.dart';
import 'package:xiyuan_pocket/services/game_player_name.dart';
import 'package:xiyuan_pocket/pages/tools/gomoku_online_page.dart';
import 'package:xiyuan_pocket/pages/tools/gomoku_room_page.dart';
import 'package:xiyuan_pocket/services/gomoku_service.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/widgets/entry_dialog.dart';
import 'package:xiyuan_pocket/widgets/gomoku_board_view.dart';

GomokuReply _room(int version,
    {String code = 'ABC234', bool nextTurn = false}) {
  return GomokuReply(ok: true, data: {
    'room': {
      'code': code,
      'version': version,
      'status': 'playing',
      'turn': nextTurn ? 2 : 1,
      'me': {'seat': 1, 'ready': true, 'host': true},
      'players': [
        {'seat': 1, 'nickname': '甲', 'online': true, 'ready': true},
        {'seat': 2, 'nickname': '乙', 'online': true, 'ready': true},
      ],
      'moves': [
        if (nextTurn) {'x': 7, 'y': 7, 'seat': 1},
      ],
    },
  });
}

class _LocalService extends GomokuService {
  final firstPoll = Completer<GomokuReply>();
  bool delayFirstPoll = false;
  bool disconnected = false;
  int players = 0;
  bool joined = false;
  int leaves = 0;
  int lobbies = 0;
  int polls = 0;
  int moves = 0;
  String? joinedCode;
  String? nickname;
  String? password;
  String? name;
  String _activeCode = 'ABC234';

  @override
  Future<GomokuReply> status() async =>
      const GomokuReply(ok: true, data: {'online': true});

  @override
  Future<GomokuReply> lobby() async {
    lobbies++;
    if (disconnected) throw StateError('offline');
    return GomokuReply(ok: true, data: {
      'officialRoom': {
        'code': 'XIYUAN',
        'name': '官方公开房间',
        'players': players,
        'joined': joined,
        'capacity': 2,
      },
      'rooms': [],
    });
  }

  @override
  Future<GomokuReply> joinRoom(String code,
      {required String nickname, String password = ''}) async {
    joinedCode = code;
    this.nickname = nickname;
    this.password = password;
    if (code != 'XIYUAN' && password != '1234') {
      return const GomokuReply(
          ok: false, code: 'wrong_password', message: '房间密码不正确');
    }
    _activeCode = code;
    return _room(1, code: code);
  }

  @override
  Future<GomokuReply> createRoom({
    required String nickname,
    required String name,
    String password = '',
  }) async {
    this.nickname = nickname;
    this.name = name;
    this.password = password;
    return _room(1);
  }

  @override
  Future<GomokuReply> room(String code) async {
    polls++;
    if (delayFirstPoll && polls == 1) return firstPoll.future;
    if (disconnected) {
      return const GomokuReply(ok: false, code: 'network_error');
    }
    return _room(moves == 0 ? 1 : 2, code: _activeCode, nextTurn: moves > 0);
  }

  @override
  Future<GomokuReply> move(String code, int x, int y) async {
    moves++;
    return _room(2, nextTurn: true);
  }

  @override
  Future<GomokuReply> leave(String code) async {
    leaves++;
    if (joined) await Future<void>.delayed(const Duration(milliseconds: 60));
    joined = false;
    players = 1;
    return const GomokuReply(ok: true);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'user_username': 'local-simulation',
      'user_remember_password': false,
    });
  });

  test('单人可以离线进入，云打印仍需网络', () {
    expect(mainServices.singleWhere((t) => t.id == 'gomoku').needsNetwork,
        isFalse);
    expect(mainServices.singleWhere((t) => t.name == '图书馆云打印').needsNetwork,
        isTrue);
  });

  testWidgets('公开房满员时只有在座玩家能返回，退出完成后才刷新大厅', (tester) async {
    final service = _LocalService()..players = 2;
    await tester
        .pumpWidget(MaterialApp(home: GomokuOnlinePage(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('房间已满'), findsOneWidget);
    await tester.tap(find.text('官方公开房间'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryDialog), findsNothing);
    service.joined = true;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回房间'));
    await tester.pumpAndSettle();
    expect(find.byType(GomokuRoomPage), findsOneWidget);
    final lobbyCount = service.lobbies;
    await tester.pump(const Duration(seconds: 11));
    expect(service.lobbies, lobbyCount);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(service.leaves, 1);
    expect(find.text('无需密码 · 1/2 人'), findsOneWidget);
    service.disconnected = true;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('连接失败，请重试'), findsOneWidget);
    service.disconnected = false;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('连接失败，请重试'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('旧昵称只允许标准玩家编号', () async {
    expect(numberedPlayerLabel('Player 8431', fallback: '白棋'), '玩家 8431');
    for (final raw in ['代理昵称', '玩家 0000', '玩家 8888额外内容', '玩家 1234\\n昵称']) {
      expect(numberedPlayerLabel(raw, fallback: '白棋'), '白棋');
    }
    await (await SharedPreferences.getInstance())
        .setInt('doudizhu_player_number', -1);
    expect(await localGamePlayerName(), matches(RegExp(r'^玩家 [1-9][0-9]{3}$')));
  });

  testWidgets('选择白棋后电脑先落黑子，思考中和应手后悔棋、重开保持白方', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: GomokuPage()));
    await tester.tap(find.text('单人模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('执白后手'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('入门'));
    await tester.pumpAndSettle();
    expect(find.text('你执白后手 · 入门'), findsOneWidget);
    final board = find.byType(GomokuBoardView);
    GomokuBoardView view() => tester.widget<GomokuBoardView>(board);
    void checkOpening() {
      expect(view().board.history.length, 1);
      expect(view().board.at(7, 7), GomokuBoard.black);
      expect(view().enabled, isTrue);
      expect(
          tester
              .widget<IconButton>(find.ancestor(
                  of: find.byIcon(Icons.undo_rounded),
                  matching: find.byType(IconButton)))
              .onPressed,
          isNull);
    }

    checkOpening();
    for (final wait in [false, true]) {
      view().onTap!(8, 7);
      await tester.pump();
      expect(view().board.at(8, 7), GomokuBoard.white);
      expect(view().enabled, isFalse);
      if (wait) {
        await tester.pump(const Duration(milliseconds: 500));
        expect(view().board.history.length, 3);
        expect(view().board.lastMove!.seat, GomokuBoard.black);
      }
      await tester.tap(find.byTooltip('撤回'));
      await tester.pump(const Duration(milliseconds: 500));
      checkOpening();
    }
    view().onTap!(8, 7);
    await tester.pump();
    await tester.tap(find.byTooltip('重新开始'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.widgetWithText(FilledButton, '重新开始'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    checkOpening();
    expect(tester.takeException(), isNull);
  });

  testWidgets('单人思考中和应手后都能悔棋，始终交还黑方', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: GomokuGamePage()));
    final board = find.byType(GomokuBoardView);
    for (final wait in [false, true]) {
      await tester.tap(board);
      await tester.pump();
      if (wait) await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<GomokuBoardView>(board).board.history.length,
          wait ? 2 : 1);
      await tester.tap(find.byTooltip('撤回'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<GomokuBoardView>(board).board.history, isEmpty);
      expect(tester.widget<GomokuBoardView>(board).enabled, isTrue);
    }
  });

  testWidgets('窄屏大字下房间码和准备操作可见，后台暂停轮询', (tester) async {
    final service = _LocalService()..delayFirstPoll = true;
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = _room(10).data!;
    final room = data['room'] as Map;
    room['status'] = 'waiting';
    room['hasPassword'] = true;
    room['players'][0]['nickname'] = '很长很长的玩家名字用来测试';
    room['players'][0]['host'] = true;
    final initial = GomokuReply(ok: true, data: data);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.35)),
          child: child!),
      home: GomokuRoomPage(
          code: 'ABC234', service: service, initialRoom: initial.room),
    ));
    service.firstPoll.complete(initial);
    await tester.pumpAndSettle();
    expect(find.text('ABC234'), findsOneWidget);
    expect(find.textContaining('很长很长'), findsNothing);
    await tester.ensureVisible(find.text('开始对局'));
    expect(tester.takeException(), isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final previous = service.polls;
    await tester.pump(const Duration(seconds: 4));
    expect(service.polls, previous);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(service.polls, greaterThan(previous));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('开房仅选填密码，窄屏深色和键盘下可提交', (tester) async {
    final service = _LocalService();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.35)),
        child: child!,
      ),
      home: GomokuOnlinePage(service: service),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开房间'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryDialog), findsOneWidget);
    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.map((field) => field.controller!.text), ['']);
    expect(fields.map((field) => field.decoration!.hintText), ['密码（可选）']);
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('创建'));
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(service.name, '');
    expect(service.nickname, matches(RegExp(r'^玩家 [1-9][0-9]{3}$')));
    expect(service.nickname, await localGamePlayerName());
    expect(service.password, '');
    expect(find.byType(GomokuRoomPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('加入支持粘贴空格和小写；密码不正确时保留输入与焦点入口', (tester) async {
    final service = _LocalService();
    await tester
        .pumpWidget(MaterialApp(home: GomokuOnlinePage(service: service)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.tap(find.widgetWithText(FilledButton, '加入'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 6 位房间码'), findsOneWidget);
    await tester.enterText(fields.at(0), 'abc 234');
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, '加入'));
    await tester.pumpAndSettle();
    expect(find.text('房间密码不正确'), findsOneWidget);
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'wrong');
    expect(service.nickname, await localGamePlayerName());
    expect(service.joinedCode, 'ABC234');
    await tester.enterText(fields.at(1), '1234');
    await tester.tap(find.widgetWithText(FilledButton, '加入'));
    await tester.pumpAndSettle();
    expect(find.byType(GomokuRoomPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('公开房直接进入并复用斗地主编号', (tester) async {
    await (await SharedPreferences.getInstance())
        .setInt('doudizhu_player_number', 4173);
    final service = _LocalService();
    await tester
        .pumpWidget(MaterialApp(home: GomokuOnlinePage(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('大厅 1 间 · 对局中 0 间'), findsOneWidget);
    await tester.tap(find.text('官方公开房间'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(service.nickname, '玩家 4173');
    expect(service.joinedCode, 'XIYUAN');
    expect(service.password, '');
    expect(find.byType(GomokuRoomPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('旧轮询不覆盖已落子，断网时保留棋盘并在重连后恢复', (tester) async {
    final service = _LocalService()..delayFirstPoll = true;
    await tester.pumpWidget(MaterialApp(
      home: GomokuRoomPage(
        code: 'ABC234',
        initialRoom: _room(1).room,
        service: service,
      ),
    ));
    await tester.pump();
    final board = find.byType(GomokuBoardView);
    await tester.tap(board);
    await tester.pump();
    expect(service.moves, 1);
    expect(tester.widget<GomokuBoardView>(board).board.history, hasLength(1));
    service.firstPoll.complete(_room(1));
    await tester.pump();
    expect(tester.widget<GomokuBoardView>(board).board.history, hasLength(1));

    service.disconnected = true;
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('连接中断，正在重连…'), findsOneWidget);
    expect(tester.widget<GomokuBoardView>(board).board.history, hasLength(1));
    expect(tester.widget<GomokuBoardView>(board).enabled, isFalse);
    service.disconnected = false;
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('连接中断，正在重连…'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('单人思考期间重新开始，过期的 AI 回合不会落到新棋盘', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: GomokuGamePage()));
    final board = find.byType(GomokuBoardView);
    await tester.tap(board);
    await tester.pump();
    expect(find.text('电脑思考中…'), findsOneWidget);
    await tester.tap(find.byTooltip('重新开始'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('当前棋局将结束。'), findsOneWidget);
    expect(tester.widget<GomokuBoardView>(board).board.history, hasLength(1));
    await tester.tap(find.widgetWithText(FilledButton, '重新开始'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.widget<GomokuBoardView>(board).board.history, isEmpty);
    expect(tester.widget<GomokuBoardView>(board).enabled, isTrue);
  });
}
