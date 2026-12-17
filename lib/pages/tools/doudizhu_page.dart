import '../../widgets/feature_tip.dart';
import '../../widgets/action_panel.dart';
import '../../widgets/game_feedback.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/doudizhu_bot.dart';
import '../../models/doudizhu_room.dart';
import '../../models/doudizhu_rules.dart';
import '../../services/app_locale.dart';
import '../../services/game_player_name.dart';
import '../../services/doudizhu_lan.dart';
import '../../services/doudizhu_local.dart';
import '../../services/doudizhu_online.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/entry_dialog.dart';

part 'doudizhu_table_view.dart';

void _notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(S.tr(message))));
}

String _errorText(Object error, {required bool online}) => switch (error) {
      DoudizhuRoomError(:final code) => switch (code) {
          'nickname' => '昵称最多 12 个字',
          'no_address' => '请先连接 Wi-Fi 或开启手机热点',
          'already_started' => '这一局已开始，等好友回到房间后再加入',
          'full' => '房间已满',
          'not_logged_in' => '请先登录掌上锡院账号',
          'room_not_found' => '房间不存在或已解散',
          'network_error' => '网络连接失败，请稍后重试',
          'control_disabled' ||
          'online_unavailable' ||
          'invalid_device_token' ||
          'missing_device_token' =>
            '暂时无法连接斗地主服务',
          'invite' => '房间不存在或已解散',
          'seat_expired' => '座位已失效，请重新加入',
          'stale' => '牌局已更新，请按当前轮次操作',
          'paused' => '等待好友重连',
          'not_ready' => '三人到齐并准备后才能开始',
          'bid' => '叫分要高于上一家',
          'must_lead' => '轮到你领出，需要打一手牌',
          'too_small' => '所选牌压不过上一手',
          'pattern' => '所选牌没有组成有效牌型',
          'turn' => '还没轮到你',
          _ => '牌局状态已变化，请重试',
        },
      _ => online ? '暂时无法连接斗地主服务' : '无法连接房间，请检查是否连接同一 Wi-Fi 或热点',
    };

class DoudizhuPage extends StatefulWidget {
  const DoudizhuPage({super.key}) : multiplayer = false;

  const DoudizhuPage._multiplayer() : multiplayer = true;
  final bool multiplayer;

  @override
  State<DoudizhuPage> createState() => _DoudizhuPageState();
}

typedef _JoinTable = Future<(DoudizhuPeer, DoudizhuState)> Function(
    String name);

class _ListedRoom {
  const _ListedRoom({
    required this.title,
    required this.players,
    required this.join,
    this.official = false,
    this.joined = false,
    this.canJoin = true,
    this.phase = DoudizhuPhase.lobby,
  });

  final String title;
  final int players;
  final _JoinTable join;
  final bool official;
  final bool joined;
  final bool canJoin;
  final DoudizhuPhase phase;
}

class _DoudizhuPageState extends State<DoudizhuPage> {
  bool _online = true;
  bool _opening = false;
  bool _loading = true;
  bool _refreshing = false;
  int _refreshRevision = 0;
  String? _error;
  List<_ListedRoom> _rooms = const [];
  Timer? _poller;

  @override
  void initState() {
    super.initState();
    if (!widget.multiplayer) return;
    unawaited(_refresh());
    _poller = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!_opening &&
          !_refreshing &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_refresh());
      }
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final revision = ++_refreshRevision;
    _refreshing = true;
    final online = _online;
    try {
      final rooms = online
          ? [
              for (final room in await DoudizhuOnlinePeer.lobby())
                _ListedRoom(
                  title: room.official
                      ? S.tr('官方公开房间')
                      : S.trArgs('{name}的牌桌', {'name': room.hostName}),
                  players: room.players,
                  official: room.official,
                  joined: room.joined,
                  canJoin: room.canJoin,
                  phase: room.phase,
                  join: (name) =>
                      DoudizhuOnlinePeer.connect(name, roomCode: room.code),
                ),
            ]
          : [
              for (final room in await DoudizhuLanRoom.discover())
                _ListedRoom(
                  title: S.trArgs('{name}的牌桌', {'name': room.hostName}),
                  players: room.players,
                  join: room.join,
                ),
            ];
      if (!mounted || revision != _refreshRevision) return;
      setState(() {
        _rooms = rooms;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || revision != _refreshRevision) return;
      setState(() {
        _rooms = const [];
        _loading = false;
        _error = _errorText(error, online: online);
      });
    } finally {
      if (revision == _refreshRevision) _refreshing = false;
    }
  }

  Future<void> _open({_ListedRoom? room, bool solo = false}) async {
    if (_opening) return;
    setState(() => _opening = true);
    final online = _online;
    DoudizhuLanHost? host;
    DoudizhuPeer? peer;
    try {
      final name = await localGamePlayerName();
      final DoudizhuState state;
      if (solo) {
        final local = DoudizhuLocalPeer(name, (
          S.trArgs('电脑 {n}', {'n': 1}),
          S.trArgs('电脑 {n}', {'n': 2}),
        ));
        peer = local;
        state = local.initial;
      } else if (room != null) {
        (peer, state) = await room.join(name);
      } else if (online) {
        (peer, state) = await DoudizhuOnlinePeer.connect(name);
      } else {
        host = await DoudizhuLanHost.create(name);
        peer = host.peer;
        state = await peer.send('state');
      }
      if (!mounted) return;
      final connection = peer;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _TablePage(
          peer: connection,
          initial: state,
          online: online,
          official: room?.official ?? false,
        ),
      ));
    } catch (error) {
      if (mounted) {
        _notice(
            context, solo ? '无法开始单人对局，请重试' : _errorText(error, online: online));
      }
    } finally {
      try {
        if (host != null) {
          await host.close();
        } else if (peer != null) {
          try {
            await peer.leave();
          } finally {
            peer.close();
          }
        }
      } catch (error) {
        debugPrint('[Doudizhu] Closing room: $error');
      } finally {
        if (mounted) {
          setState(() => _opening = false);
          if (!solo) unawaited(_refresh());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.multiplayer
      ? _multiplayerLobby()
      : StyledPageScaffold(
          appBar: AppBar(centerTitle: true, title: Text(S.tr('斗地主')), actions: [
            const FeatureTip(FeatureHelp.cards, child: GameFeedback('ddz')),
            IconButton(
                onPressed: () => _showRules(context),
                tooltip: S.tr('玩法说明'),
                icon: const Icon(Icons.help_outline_rounded)),
          ]),
          body: SafeArea(
              child: ListView(
                  padding: const EdgeInsets.all(AppTheme.gapLg),
                  children: [
                AppCard(
                    radius: AppTheme.radiusLg,
                    padding: const EdgeInsets.all(18),
                    child: Row(children: [
                      ExcludeSemantics(
                          child: SizedBox(
                              width: 90,
                              height: 84,
                              child:
                                  Stack(alignment: Alignment.center, children: [
                                for (var i = 0; i < 3; i++)
                                  Transform.translate(
                                      offset: Offset(
                                          (i - 1) * 14, (i - 1).abs() * 4),
                                      child: Transform.rotate(
                                          angle: (i - 1) * 0.18,
                                          child: _Face(id: 40 + i, width: 44))),
                              ]))),
                      const SizedBox(width: 16),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(S.tr('斗地主'),
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w700)),
                            Text(S.tr('三人叫分，先出完手牌的一方获胜。'),
                                style: TextStyle(color: context.textSecondary)),
                          ])),
                    ])),
                const SizedBox(height: 16),
                _mode(Icons.person_outline_rounded, '单人模式', '与两位电脑对局',
                    () => _open(solo: true)),
                const SizedBox(height: 12),
                _mode(
                    Icons.groups_outlined,
                    '多人联机',
                    '在线联机 / 局域网联机',
                    () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) =>
                                const DoudizhuPage._multiplayer()))),
              ])),
        );

  Widget _mode(
          IconData icon, String title, String subtitle, VoidCallback action) =>
      AppCard(
          radius: AppTheme.radiusLg,
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            minVerticalPadding: 14,
            leading: CircleAvatar(
                backgroundColor: context.iconTintBg,
                child: Icon(icon, color: context.textPrimary)),
            title: Text(S.tr(title),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(S.tr(subtitle)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _opening ? null : action,
          ));

  Widget _multiplayerLobby() => StyledPageScaffold(
        appBar: AppBar(
          title: Text(S.tr('多人联机')),
          actions: [
            IconButton(
              onPressed: _opening ? null : _refresh,
              tooltip: S.tr('刷新房间'),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              onPressed: () => _showRules(context),
              tooltip: S.tr('玩法说明'),
              icon: const Icon(Icons.help_outline_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppTheme.gapLg),
              children: [
                if (!kIsWeb) ...[
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: true, label: Text(S.tr('在线联机'))),
                      ButtonSegment(value: false, label: Text(S.tr('局域网联机'))),
                    ],
                    selected: {_online},
                    onSelectionChanged: _opening
                        ? null
                        : (values) {
                            setState(() {
                              _online = values.single;
                              _rooms = const [];
                              _loading = true;
                              _error = null;
                            });
                            unawaited(_refresh());
                          },
                  ),
                  const SizedBox(height: AppTheme.gapLg),
                ],
                if (_online) ...[
                  AppCard(
                      radius: AppTheme.radiusLg,
                      padding: const EdgeInsets.all(14),
                      child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.circle,
                                  size: 9,
                                  color: _loading
                                      ? context.textTertiary
                                      : _error == null
                                          ? context.successColor
                                          : context.warningColor),
                              const SizedBox(width: 8),
                              Text(S.tr(_loading
                                  ? '正在连接服务器…'
                                  : _error == null
                                      ? '服务器在线'
                                      : _error == '请先登录掌上锡院账号'
                                          ? '需要先登录'
                                          : '服务器连接失败')),
                            ]),
                            if (!_loading && _error == null)
                              Text(
                                  S.trArgs('可加入 {n} 间', {
                                    'n': _rooms.where((r) => r.canJoin).length
                                  }),
                                  style:
                                      TextStyle(color: context.textSecondary)),
                          ])),
                  const SizedBox(height: AppTheme.gapMd),
                ],
                OutlinedButton.icon(
                  onPressed: _opening ? null : () => _open(),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(S.tr('创建房间')),
                ),
                const SizedBox(height: AppTheme.gapLg),
                if (_opening || _loading) const LinearProgressIndicator(),
                if (!_loading && _rooms.isEmpty)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppTheme.gapXl),
                    child: Text(
                      S.tr(_error ??
                          (_online ? '大厅里还没有房间' : '未找到房间，请连接同一 Wi-Fi 或热点')),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.textSecondary),
                    ),
                  ),
                for (final room in _rooms) ...[
                  _roomTile(room),
                  const SizedBox(height: AppTheme.gapSm),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _roomTile(_ListedRoom room) => AppCard(
        radius: AppTheme.radiusMd,
        child: ListTile(
          leading:
              Icon(room.official ? Icons.stars_rounded : Icons.groups_rounded),
          title: Text(room.title),
          subtitle: Text(S.trArgs('{n}/3 人', {'n': room.players})),
          trailing: Text(S.tr(room.joined
              ? '继续'
              : room.canJoin
                  ? '加入'
                  : room.phase == DoudizhuPhase.lobby
                      ? '房间已满'
                      : '对局中')),
          onTap: _opening || (!room.joined && !room.canJoin)
              ? null
              : () => _open(room: room),
        ),
      );
}

Future<void> _showRules(BuildContext context, {bool solo = false}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => EntryDialog(
        title: S.tr('玩法说明'),
        action: S.tr('知道了'),
        onSave: () => Navigator.of(dialog).pop(),
        children: [
          for (final text in [
            '三人各发 17 张牌，最高叫分者拿三张底牌。叫到 3 分直接成为地主，三家不叫则重发。',
            '地主先出。跟牌需同牌型、同张数且点数更高。炸弹可压普通牌，王炸最大。连续两家不出后，最后出牌者重新领出。',
            '顺子、连对和飞机的连续部分只到 A。单翅可以拆成两张同点数牌，不能同时带两张王。四带二可以带一对，四带两对须为不同点数。',
            '地主出完牌，或任一农民出完牌即结算。炸弹、王炸、春天和反春各翻一倍。',
            if (!solo) '掉线后留约 60 秒重连。房主关闭牌桌时本局结束。',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.gapMd),
              child: Text(S.tr(text)),
            ),
        ],
      ),
    );

class _TablePage extends StatefulWidget {
  const _TablePage(
      {required this.peer,
      required this.initial,
      required this.online,
      required this.official});
  final DoudizhuPeer peer;
  final DoudizhuState initial;
  final bool online;
  final bool official;

  @override
  State<_TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<_TablePage> {
  late DoudizhuState _state = widget.initial;
  final _selected = <int>{};

  void _suggestCards() {
    final options = DoudizhuBot.suggestions(_state);
    if (options.isEmpty) {
      _notice(context, '未找到可用提示');
      return;
    }
    final index = options.indexWhere((cards) =>
        cards.length == _selected.length && cards.every(_selected.contains));
    setState(() {
      _selected
        ..clear()
        ..addAll(options[(index + 1) % options.length]);
    });
  }

  Timer? _timer;
  final _sinceContact = Stopwatch()..start();
  bool _refreshing = false;
  bool _acting = false;
  bool _leaving = false;
  bool _confirmingExit = false;
  bool _disconnected = false;
  bool _expired = false;
  int _activity = 0;
  bool _landscape = false;
  Timer? _dealTimer;
  bool _reduceMotion = false;
  bool _checkedInitialDeal = false;
  bool get _dealing => _dealTimer?.isActive ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = (MediaQuery.disableAnimationsOf(context) ||
        !GameFeedback.motion('ddz'));
    if (!_checkedInitialDeal) {
      _checkedInitialDeal = true;
      _beginDeal(_state);
    } else if (_reduceMotion) {
      _dealTimer?.cancel();
    }
  }

  void _beginDeal(DoudizhuState state) {
    _dealTimer?.cancel();
    if (_reduceMotion ||
        state.phase != DoudizhuPhase.bidding ||
        state.players.any((p) => p?.action != null)) {
      return;
    }
    _dealTimer = Timer(_dealDuration, () {
      if (mounted) setState(() {});
    });
  }

  void _setTableOrientation(bool landscape) {
    if (_landscape == landscape) return;
    _landscape = landscape;
    unawaited(SystemChrome.setPreferredOrientations(landscape
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]));
  }

  bool get _solo => widget.peer is DoudizhuLocalPeer;

  @override
  void initState() {
    super.initState();
    _setTableOrientation(_state.phase != DoudizhuPhase.lobby);
    _timer = Timer.periodic(
        Duration(milliseconds: _solo ? 650 : (widget.online ? 1300 : 950)),
        (_) {
      if (_solo &&
          (_dealing ||
              _state.turn == null ||
              _state.myTurn ||
              ModalRoute.of(context)?.isCurrent != true ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.paused ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.hidden)) {
        return;
      }
      unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dealTimer?.cancel();
    _setTableOrientation(false);
    super.dispose();
  }

  final _plays = <String>[];
  void _showPlays() {
    showDialog<void>(
        context: context,
        builder: (ctx) => ActionPanel(
            title: '本局出牌',
            caption: '仅记录本机看到的公开出牌，最新在前。联机重连时可能有遗漏。',
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_plays.isEmpty) const Text('还没有出牌'),
                  for (final line in _plays.reversed)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text(line))
                ])));
  }

  void _record(DoudizhuState next) {
    if (next.deal != _state.deal || next.phase == DoudizhuPhase.lobby) {
      _plays.clear();
    }
    if (next.version <= _state.version) return;
    String? sound;
    if (next.deal != _state.deal) {
      sound = 'deal';
    }
    if (next.leader != null &&
        next.leader! >= 0 &&
        next.leader! < next.players.length &&
        next.trick.isNotEmpty &&
        next.trick.every((v) => v >= 0 && v < 54) &&
        (!listEquals(_state.trick, next.trick) ||
            _state.leader != next.leader)) {
      final cards = next.trick
          .map((id) => DoudizhuRules.ranks[DoudizhuRules.rankOf(id)])
          .join(' ');
      final kind = DoudizhuRules.classify(next.trick)?.kind;
      final name = next.leader == next.you
          ? '我'
          : next.players[next.leader!]?.name ?? '对家';
      _plays.add('$name · ${kind?.label ?? '出牌'}   $cards');
      sound = kind == DoudizhuKind.bomb || kind == DoudizhuKind.rocket
          ? 'bomb'
          : 'cards';
    }
    if (next.phase == DoudizhuPhase.finished &&
        _state.phase != next.phase &&
        next.winner != null) {
      sound = (next.winner == next.landlord) == (next.you == next.landlord)
          ? 'win'
          : 'lose';
    }
    if (sound != null) GameFeedback.cue('ddz', sound, touch: _acting);
  }

  void _update(DoudizhuState next) {
    if (!mounted || next.version < _state.version) return;
    _sinceContact.reset();
    _setTableOrientation(next.phase != DoudizhuPhase.lobby);
    if (!_disconnected &&
        next.version == _state.version &&
        next.pauseSeconds == _state.pauseSeconds &&
        listEquals(next.players, _state.players)) {
      return;
    }
    _record(next);
    setState(() {
      if (next.deal != _state.deal || next.phase != _state.phase) {
        _selected.clear();
        _beginDeal(next);
      } else if (_dealing && next.players.any((p) => p?.action != null)) {
        _dealTimer?.cancel();
      }
      _selected.removeWhere((card) => !next.hand.contains(card));
      _state = next;
      _disconnected = false;
    });
  }

  Future<void> _refresh() async {
    if (_refreshing || _acting || _expired || _leaving) return;
    _refreshing = true;
    final activity = _activity;
    try {
      final next = await widget.peer.send('state');
      if (activity == _activity) _update(next);
    } catch (error) {
      if (mounted && activity == _activity) {
        setState(() {
          _disconnected = true;
          _expired = _sinceContact.elapsed >= DoudizhuRoom.expiresAfter ||
              (error is DoudizhuRoomError &&
                  (error.code == 'seat_expired' ||
                      error.code == 'room_not_found' ||
                      error.code == 'not_logged_in'));
        });
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _act(String action, {int? bid}) async {
    if (_acting || _disconnected || _leaving || _dealing) return;
    GameFeedback.prepare('ddz');
    final startingState = _state;
    _activity++;
    setState(() => _acting = true);
    try {
      final response = await widget.peer.send(
        action,
        version: _state.version,
        bid: bid,
        cards: action == 'play' ? _selected.toList() : null,
      );
      if (!mounted || _leaving) return;
      if (action == 'pass' || action == 'bid') {
        GameFeedback.cue('ddz', action, touch: true);
      } else if (action != 'play' && response.deal == _state.deal) {
        GameFeedback.play('ddz');
      }
      if (action == 'pass') _selected.clear();
      _update(response);
    } on DoudizhuRoomError catch (error) {
      if (action == 'ready' && error.code == 'stale') {
        try {
          final latest = await widget.peer.send('state');
          if (!mounted || _leaving) return;
          _update(latest);
          // Ready is a toggle on the wire. Only retry if our intended state
          // still differs, and we are still a guest in the same round.
          if (latest.phase == DoudizhuPhase.lobby &&
              !latest.isHost &&
              latest.deal == startingState.deal &&
              latest.players[latest.you]!.ready ==
                  startingState.players[startingState.you]!.ready) {
            _update(await widget.peer.send('ready', version: latest.version));
          }
        } catch (retryError) {
          if (mounted) {
            _notice(context, _errorText(retryError, online: widget.online));
          }
        }
      } else if (mounted) {
        _notice(context, _errorText(error, online: widget.online));
      }
    } catch (error) {
      if (mounted) _notice(context, _errorText(error, online: widget.online));
    } finally {
      if (mounted) {
        setState(() => _acting = false);
        if (!_solo) unawaited(_refresh());
      }
    }
  }

  Future<void> _leave() async {
    if (_leaving || _confirmingExit) return;
    if ((_solo &&
            (_state.phase == DoudizhuPhase.finished ||
                _state.phase == DoudizhuPhase.lobby)) ||
        (_state.phase == DoudizhuPhase.lobby &&
            (!_state.isHost || widget.official))) {
      _leaving = true;
      Navigator.of(context).pop();
      return;
    }
    _confirmingExit = true;
    final closesTable = _state.isHost && !widget.official;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => EntryDialog(
        title: S.tr(closesTable ? '关闭牌桌' : '离开牌桌'),
        action: S.tr('确认离开'),
        onSave: () => Navigator.of(dialog).pop(true),
        children: [
          Text(S.tr(closesTable && !_solo ? '关闭后好友会断开连接。' : '对局中离开会结束本局。')),
        ],
      ),
    );
    if (!mounted) return;
    _confirmingExit = false;
    if (confirmed == true) {
      _leaving = true;
      Navigator.of(context).pop();
    }
  }

  bool get _canAct => !_acting && !_disconnected && _state.pauseSeconds == null;

  @override
  Widget build(BuildContext context) {
    final lobby = _state.phase == DoudizhuPhase.lobby;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: !lobby
          ? _gameTable()
          : StyledPageScaffold(
              appBar: AppBar(
                title: Text(S.tr(_solo
                    ? '单人模式'
                    : widget.official
                        ? '官方公开房间'
                        : '斗地主')),
                actions: [
                  IconButton(
                      onPressed: () => _showRules(context, solo: _solo),
                      tooltip: S.tr('玩法说明'),
                      icon: const Icon(Icons.help_outline_rounded)),
                ],
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    if (_disconnected || _state.pauseSeconds != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppTheme.gapLg,
                          AppTheme.gapXs,
                          AppTheme.gapLg,
                          AppTheme.gapSm,
                        ),
                        child: Text(
                          _expired
                              ? S.tr('座位已失效，请重新加入')
                              : _disconnected
                                  ? S.tr('正在重连 · 暂停出牌')
                                  : S.trArgs('等待好友重连 · {n} 秒',
                                      {'n': _state.pauseSeconds!}),
                          style: TextStyle(color: context.warningColor),
                        ),
                      ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(AppTheme.gapLg),
                        children: _lobby(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppTheme.gapLg,
                          AppTheme.gapSm, AppTheme.gapLg, AppTheme.gapMd),
                      child: SizedBox(
                          width: double.infinity, child: _waitingAction()),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _lobby() {
    final seated = _state.players.nonNulls.length;
    final ready =
        _state.players.nonNulls.where((p) => p.ready && p.online).length;
    final title = _solo
        ? '单人模式'
        : seated < 3
            ? '等待三人入座'
            : ready == 3
                ? '三人已就绪'
                : '等待玩家准备';
    final hint = _solo
        ? S.tr('两位电脑已就座，由你开始发牌。')
        : seated < 3
            ? S.trArgs('还差 {n} 人，可从大厅加入', {'n': 3 - seated})
            : ready == 3
                ? S.tr(_state.isHost ? '现在可以开始发牌' : '等待房主开始发牌')
                : S.trArgs('已准备 {n}/3 人', {'n': ready});
    return [
      AppCard(
          radius: AppTheme.radiusLg,
          color: _felt,
          padding: const EdgeInsets.all(20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(S.tr(title),
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 22))),
              const Icon(Icons.groups_rounded, color: _gold, size: 20),
              const SizedBox(width: 6),
              Text('$seated/3', style: const TextStyle(color: _gold)),
            ]),
            const SizedBox(height: 10),
            Text(hint, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 18),
            Row(children: [
              for (final player in _state.players)
                Expanded(
                    child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  height: 4,
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: player == null
                          ? Colors.white24
                          : player.ready && player.online
                              ? _gold
                              : Colors.white70),
                ))
            ]),
          ])),
      if (_state.reason == 'host_changed')
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(S.tr('房主已离开，牌桌已重新开放'))),
      const SizedBox(height: 16),
      AppCard(
          radius: AppTheme.radiusLg,
          child: Column(children: [
            for (var seat = 0; seat < 3; seat++) ...[
              if (seat > 0) const Divider(height: 1, indent: 60),
              _seat(seat),
            ],
          ])),
    ];
  }

  Widget _waitingAction() {
    final host = _state.isHost;
    final ready = _state.players[_state.you]!.ready;
    final canStart =
        _state.players.every((p) => p != null && p.online && p.ready);
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: _canAct && (!host || canStart)
          ? () => _act(host ? 'start' : 'ready')
          : null,
      icon: Icon(host ? Icons.play_arrow_rounded : Icons.check_rounded),
      label: Text(S.tr(host
          ? '开始游戏'
          : ready
              ? '取消准备'
              : '准备')),
    );
  }

  Widget _gameTable() => _GameTable(
        state: _state,
        selected: _selected,
        controls: _controls(),
        dealing: _dealing,
        notice: _expired
            ? S.tr('座位已失效，请重新加入')
            : _disconnected
                ? S.tr('正在重连 · 暂停出牌')
                : _state.pauseSeconds != null
                    ? S.trArgs('等待好友重连 · {n} 秒', {'n': _state.pauseSeconds!})
                    : null,
        onHistory: _showPlays,
        onSettings: () {
          if (!mounted) return;
          setState(() {
            _reduceMotion = MediaQuery.disableAnimationsOf(context) ||
                !GameFeedback.motion('ddz');
            if (_reduceMotion) _dealTimer?.cancel();
          });
        },
        onLeave: _leave,
        onRules: () => _showRules(context, solo: _solo),
        clearSelection: () => setState(_selected.clear),
        select: _state.phase != DoudizhuPhase.playing || !_canAct
            ? null
            : (cards) => setState(() {
                  _selected
                    ..clear()
                    ..addAll(cards);
                }),
      );

  Widget _seat(int seat) {
    final player = _state.players[seat];
    final title = player?.name ?? S.tr('空座位');
    final role = [if (seat == 0) S.tr('房主'), if (seat == _state.you) S.tr('我')]
        .join(' · ');
    final status = player == null
        ? null
        : S.tr(!player.online
            ? '暂离'
            : player.ready
                ? '已准备'
                : '未准备');
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          CircleAvatar(
              backgroundColor: context.subtleFill,
              child: Icon(
                  player == null
                      ? Icons.chair_outlined
                      : _solo && seat != _state.you
                          ? Icons.smart_toy_outlined
                          : Icons.person_outline_rounded,
                  color: context.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: player == null
                            ? context.textTertiary
                            : context.textPrimary)),
                if (role.isNotEmpty)
                  Text(role,
                      style: TextStyle(
                          color: context.textSecondary, fontSize: 12)),
              ])),
          if (status != null)
            Text(status,
                style: TextStyle(
                    fontSize: 13,
                    color: player!.ready && player.online
                        ? context.successColor
                        : context.textSecondary)),
        ]));
  }

  Widget _controls() {
    final state = _state;
    final enabled = _canAct && !_dealing && state.myTurn;
    final buttons = <Widget>[];
    String? feedback;
    switch (state.phase) {
      case DoudizhuPhase.lobby:
        return _waitingAction();
      case DoudizhuPhase.bidding:
        buttons.add(OutlinedButton(
            onPressed: enabled ? () => _act('bid', bid: 0) : null,
            child: Text(S.tr('不叫'))));
        for (var value = state.bid + 1; value <= 3; value++) {
          buttons.add(FilledButton(
              onPressed: enabled ? () => _act('bid', bid: value) : null,
              child: Text(S.trArgs('叫 {n} 分', {'n': value}))));
        }
      case DoudizhuPhase.playing:
        final selected = DoudizhuRules.classify(_selected.toList());
        final previous = DoudizhuRules.classify(state.trick);
        final allowed = selected != null &&
            (previous == null || DoudizhuRules.beats(selected, previous));
        if (_selected.isNotEmpty) {
          feedback = selected == null
              ? '所选牌没有组成有效牌型'
              : allowed
                  ? selected.kind.label
                  : '所选牌压不过上一手';
        }
        buttons.addAll([
          OutlinedButton(
            onPressed: enabled && previous != null ? () => _act('pass') : null,
            child: Text(S.tr('不出')),
          ),
          OutlinedButton(
            onPressed: enabled ? _suggestCards : null,
            child: Text(S.tr('提示')),
          ),
          FilledButton(
            onPressed: enabled && allowed ? () => _act('play') : null,
            child: Text(S.tr('出牌')),
          ),
        ]);
      case DoudizhuPhase.finished:
      case DoudizhuPhase.aborted:
        if (state.isHost) {
          buttons.add(FilledButton(
            onPressed: _canAct ? () => _act('again') : null,
            child: Text(S.tr(_solo ? '再来一局' : '回到房间')),
          ));
        } else {
          feedback = '等待房主返回房间';
        }
    }
    return Column(
      children: [
        if (feedback != null)
          Text(S.tr(feedback), style: const TextStyle(color: Colors.white70)),
        Wrap(
            alignment: WrapAlignment.center,
            spacing: AppTheme.gapSm,
            runSpacing: AppTheme.gapXs,
            children: buttons),
      ],
    );
  }
}
