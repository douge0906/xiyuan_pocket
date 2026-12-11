import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/doudizhu_room.dart';
import '../../models/doudizhu_rules.dart';
import '../../services/app_locale.dart';
import '../../services/doudizhu_lan.dart';
import '../../services/doudizhu_local.dart';
import '../../services/doudizhu_online.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/entry_dialog.dart';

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
  const DoudizhuPage({super.key});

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

  Future<String> _playerName() async {
    const key = 'doudizhu_player_number';
    final prefs = await SharedPreferences.getInstance();
    var number = prefs.getInt(key);
    if (number == null) {
      number = 1000 + Random.secure().nextInt(9000);
      await prefs.setInt(key, number);
    }
    return S.trArgs('玩家 {n}', {'n': number});
  }

  Future<void> _open({_ListedRoom? room, bool solo = false}) async {
    if (_opening) return;
    setState(() => _opening = true);
    final online = _online;
    DoudizhuLanHost? host;
    DoudizhuPeer? peer;
    try {
      final name = await _playerName();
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
      if (host != null) {
        await host.close();
      } else if (peer != null) {
        try {
          await peer.leave();
        } catch (_) {}
        peer.close();
      }
      if (mounted) {
        setState(() => _opening = false);
        if (!solo) unawaited(_refresh());
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.scaffoldColor,
        appBar: AppBar(
          title: Text(S.tr('斗地主')),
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
                FilledButton.icon(
                  onPressed: _opening ? null : () => _open(solo: true),
                  icon: const Icon(Icons.smart_toy_outlined),
                  label: Text(S.tr('单人模式')),
                ),
                const SizedBox(height: AppTheme.gapLg),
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
  Timer? _timer;
  final _sinceContact = Stopwatch()..start();
  bool _refreshing = false;
  bool _acting = false;
  bool _leaving = false;
  bool _confirmingExit = false;
  bool _disconnected = false;
  bool _expired = false;
  int _activity = 0;
  bool get _solo => widget.peer is DoudizhuLocalPeer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
        Duration(milliseconds: _solo ? 650 : (widget.online ? 1300 : 950)),
        (_) {
      if (_solo &&
          (_state.turn == null ||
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
    super.dispose();
  }

  void _update(DoudizhuState next) {
    if (!mounted || next.version < _state.version) return;
    _sinceContact.reset();
    if (!_disconnected &&
        next.version == _state.version &&
        next.pauseSeconds == _state.pauseSeconds &&
        listEquals(next.players, _state.players)) {
      return;
    }
    setState(() {
      if (next.deal != _state.deal) _selected.clear();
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
    if (_acting || _disconnected || _leaving) return;
    _activity++;
    setState(() => _acting = true);
    try {
      _update(await widget.peer.send(
        action,
        version: _state.version,
        bid: bid,
        cards: action == 'play' ? _selected.toList() : null,
      ));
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
    if (_solo && _state.phase == DoudizhuPhase.finished) {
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

  bool get _canAct => !_acting && !_disconnected;

  @override
  Widget build(BuildContext context) {
    final lobby = _state.phase == DoudizhuPhase.lobby;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        backgroundColor: context.scaffoldColor,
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
                            ? S.tr('连接中断，正在重连')
                            : S.trArgs(
                                '等待好友重连 · {n} 秒', {'n': _state.pauseSeconds!}),
                    style: TextStyle(color: context.warningColor),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppTheme.gapLg),
                  children: lobby ? _lobby() : _game(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTheme.gapLg,
                    AppTheme.gapSm, AppTheme.gapLg, AppTheme.gapMd),
                child: _controls(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _lobby() => [
        Text(S.tr('等待三人入座'),
            style: const TextStyle(
                fontSize: AppTheme.fontDisplay, fontWeight: FontWeight.w700)),
        if (_state.reason == 'host_changed') Text(S.tr('房主已离开，牌桌已重新开放')),
        const SizedBox(height: AppTheme.gapMd),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTheme.gapSm),
            child: _seat(i, inGame: false),
          ),
      ];

  List<Widget> _game() {
    final state = _state;
    final others = [(state.you + 2) % 3, (state.you + 1) % 3];
    final canSelect = state.phase == DoudizhuPhase.playing && !_acting;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _seat(others[0], inGame: true)),
          const SizedBox(width: AppTheme.gapSm),
          Expanded(child: _seat(others[1], inGame: true)),
        ],
      ),
      const SizedBox(height: AppTheme.gapMd),
      _playingSurface(),
      const SizedBox(height: AppTheme.gapLg),
      Row(
        children: [
          Expanded(
              child: Text(
            state.landlord == null
                ? S.tr('我的手牌')
                : '${S.tr('我的手牌')} · ${S.tr(state.landlord == state.you ? '地主' : '农民')}',
            style: const TextStyle(
                fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600),
          )),
          if (_selected.isNotEmpty)
            TextButton(
                onPressed: () => setState(_selected.clear),
                child: Text(S.tr('清空选择'))),
        ],
      ),
      const SizedBox(height: AppTheme.gapSm),
      _CardStrip(
        cards: state.hand,
        width: 38,
        selected: _selected,
        onTap: !canSelect
            ? null
            : (card) => setState(() {
                  if (!_selected.remove(card)) _selected.add(card);
                }),
      ),
    ];
  }

  Widget _seat(int seat, {required bool inGame}) {
    final player = _state.players[seat];
    final current = _state.turn == seat;
    final title = player?.name ?? S.tr('空座位');
    final notes = <String>[
      if (seat == 0) S.tr('房主'),
      if (seat == _state.you) S.tr('我'),
      if (inGame && _state.landlord != null)
        S.tr(seat == _state.landlord ? '地主' : '农民'),
      if (player != null)
        if (!player.online)
          S.tr('暂离')
        else if (!inGame)
          S.tr(player.ready ? '已准备' : '未准备')
        else
          S.trArgs('剩 {n} 张', {'n': player.remaining}),
      if (player?.action case final action?)
        S.tr(switch (action) {
          'bid_1' => '叫 1 分',
          'bid_2' => '叫 2 分',
          'bid_3' => '叫 3 分',
          'no_bid' => '不叫',
          _ => '不出',
        }),
    ];
    return Container(
      padding: const EdgeInsets.all(AppTheme.gapMd),
      decoration: BoxDecoration(
        color: current
            ? context.successColor.withValues(alpha: 0.10)
            : context.surfaceColor,
        borderRadius: AppTheme.radiusMdAll,
        border: Border.all(
            color: current ? context.successColor : context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppTheme.fontBody, fontWeight: FontWeight.w700)),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: AppTheme.gapXs),
            Text(notes.join(' · '),
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: AppTheme.fontSmall)),
          ],
        ],
      ),
    );
  }

  Widget _playingSurface() {
    final state = _state;
    final name =
        state.turn == null ? '' : state.players[state.turn!]?.name ?? '';
    final status = switch (state.phase) {
      DoudizhuPhase.bidding =>
        state.myTurn ? S.tr('轮到你叫分') : S.trArgs('等待 {name} 叫分', {'name': name}),
      DoudizhuPhase.playing => state.myTurn
          ? S.tr(state.trick.isEmpty ? '轮到你领出' : '轮到你出牌')
          : S.trArgs('等待 {name} 出牌', {'name': name}),
      DoudizhuPhase.finished =>
        S.tr(state.winner == state.landlord ? '地主获胜' : '农民获胜'),
      DoudizhuPhase.aborted =>
        S.tr(state.reason == 'left' ? '玩家离开，本局结束' : '重连超时，本局结束'),
      _ => '',
    };
    final trick = DoudizhuRules.classify(state.trick);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.gapLg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            context.successColor.withValues(alpha: 0.18),
            context.successColor.withValues(alpha: 0.06),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: AppTheme.radiusLgAll,
        border: Border.all(color: context.successColor.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(status,
              style: const TextStyle(
                  fontSize: AppTheme.fontHeading, fontWeight: FontWeight.w700)),
          if (state.bid > 0)
            Text(
                S.trArgs('底分 {bid} · ×{multiple}',
                    {'bid': state.bid, 'multiple': state.multiplier}),
                style: TextStyle(color: context.textSecondary)),
          if (state.reason == 'redeal') Text(S.tr('三家未叫分，已重新发牌')),
          if (state.bottom.isNotEmpty) ...[
            const SizedBox(height: AppTheme.gapMd),
            Row(
              children: [
                Text(S.tr('底牌')),
                const SizedBox(width: AppTheme.gapSm),
                Expanded(child: _CardStrip(cards: state.bottom, width: 29)),
              ],
            ),
          ],
          if (trick != null) ...[
            const SizedBox(height: AppTheme.gapMd),
            Text(
                '${state.players[state.leader!]?.name ?? ''} · ${S.tr(trick.kind.label)}'),
            const SizedBox(height: AppTheme.gapXs),
            _CardStrip(cards: state.trick, width: 32),
          ],
          if (state.scores case final scores?) ...[
            const SizedBox(height: AppTheme.gapMd),
            if (state.spring != null)
              Text(S.tr(state.spring == 'spring' ? '春天' : '反春')),
            for (var seat = 0; seat < scores.length; seat++)
              Text('${state.players[seat]?.name ?? S.tr('玩家')}  '
                  '${scores[seat] > 0 ? '+' : ''}${scores[seat]}'),
          ],
        ],
      ),
    );
  }

  Widget _controls() {
    final state = _state;
    final enabled = _canAct && state.myTurn;
    final buttons = <Widget>[];
    String? feedback;
    switch (state.phase) {
      case DoudizhuPhase.lobby:
        if (state.isHost) {
          buttons.add(FilledButton(
            onPressed: _canAct &&
                    state.players.every((p) => p != null && p.online && p.ready)
                ? () => _act('start')
                : null,
            child: Text(S.tr('开始游戏')),
          ));
        } else {
          final ready = state.players[state.you]!.ready;
          buttons.add(FilledButton(
            onPressed: _canAct ? () => _act('ready') : null,
            child: Text(S.tr(ready ? '取消准备' : '准备')),
          ));
        }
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
          Text(S.tr(feedback), style: TextStyle(color: context.textSecondary)),
        Wrap(
            alignment: WrapAlignment.center,
            spacing: AppTheme.gapSm,
            runSpacing: AppTheme.gapXs,
            children: buttons),
      ],
    );
  }
}

class _CardStrip extends StatelessWidget {
  const _CardStrip(
      {required this.cards,
      required this.width,
      this.selected = const {},
      this.onTap});

  final List<int> cards;
  final double width;
  final Set<int> selected;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppTheme.gapXs,
      runSpacing: AppTheme.gapXs,
      children: [
        for (final id in cards)
          _PlayingCard(
            key: ValueKey(id),
            id: id,
            width: width,
            raised: selected.contains(id),
            onTap: onTap == null ? null : () => onTap!(id),
          ),
      ],
    );
  }
}

class _PlayingCard extends StatelessWidget {
  const _PlayingCard(
      {super.key,
      required this.id,
      required this.width,
      required this.raised,
      this.onTap});

  final int id;
  final double width;
  final bool raised;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final joker = id >= 52;
    final rank = DoudizhuRules.ranks[DoudizhuRules.rankOf(id)];
    final suit = joker ? '' : DoudizhuRules.suits[id % 4];
    final warm = id == 53 || (!joker && id.isOdd);
    final color = warm ? context.dangerColor : context.textPrimary;
    return Semantics(
      button: onTap != null,
      selected: onTap == null ? null : raised,
      label: '$rank$suit',
      onTap: onTap,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: width * 1.52 + AppTheme.gapXs,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            margin: EdgeInsets.only(
                top: raised ? 0 : AppTheme.gapXs,
                bottom: raised ? AppTheme.gapXs : 0),
            padding: const EdgeInsets.all(AppTheme.gapXs),
            decoration: BoxDecoration(
              color: raised
                  ? context.successColor.withValues(alpha: 0.15)
                  : context.surfaceColor,
              borderRadius: AppTheme.radiusSmAll,
              border: Border.all(
                  color: raised ? context.successColor : context.borderColor,
                  width: raised ? 1.5 : 1),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  Text(rank,
                      style: TextStyle(
                          color: color,
                          fontSize: AppTheme.fontHeading,
                          fontWeight: FontWeight.w800,
                          height: 1.1)),
                  if (!joker)
                    Text(suit,
                        style: TextStyle(
                            color: color,
                            fontSize: AppTheme.fontTitle,
                            height: 1.0)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
