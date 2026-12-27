import '../../widgets/deer_art.dart';
import '../../widgets/gomoku_replay.dart';
import '../../widgets/game_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/gomoku.dart';
import '../../services/app_locale.dart';
import '../../services/game_player_name.dart';
import '../../services/gomoku_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/gomoku_actions.dart';
import '../../widgets/gomoku_board_view.dart';

/// 房间页：等待大厅 + 对局 + 终局，状态靠 1.5s 轮询同步。
class GomokuRoomPage extends StatefulWidget {
  const GomokuRoomPage({
    super.key,
    required this.code,
    this.service = const GomokuService(),
    this.initialRoom,
  });

  final String code;
  final GomokuService service;
  final GomokuRoom? initialRoom;

  @override
  State<GomokuRoomPage> createState() => _GomokuRoomPageState();
}

class _GomokuRoomPageState extends State<GomokuRoomPage>
    with WidgetsBindingObserver {
  static const Duration _pollInterval = Duration(milliseconds: 1500);

  GomokuRoom? _room;
  String? _error;
  bool _busy = false;
  bool _polling = false;
  bool _left = false;
  bool _closed = false;
  bool _foreground = true;
  int _requestEpoch = 0;
  Timer? _timer;

  bool get _canAct => !_busy && !_left && !_closed && _error == null;

  @override
  void initState() {
    super.initState();
    _room = widget.initialRoom;
    WidgetsBinding.instance.addObserver(this);
    _resumePolling();
  }

  void _resumePolling() {
    if (_left || _closed) return;
    _poll();
    _timer ??= Timer.periodic(_pollInterval, (_) => _poll());
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (foreground) {
      _resumePolling();
    } else {
      _requestEpoch++;
      _stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPolling();
    if (!_left && !_closed) unawaited(_leave());
    super.dispose();
  }

  void _applyRoom(GomokuRoom room) {
    if (_room != null && room.version < _room!.version) return;
    final old = _room;
    if (old != null && old.version < room.version) {
      if (!old.isFinished && room.isFinished) {
        GameFeedback.cue(
            'gomoku',
            room.winner == GomokuBoard.draw
                ? 'draw'
                : room.winner == room.me?.seat
                    ? 'win'
                    : 'lose');
      } else if (room.moves.length > old.moves.length) {
        if (room.moves.last.seat == room.me?.seat) {
          GameFeedback.play('gomoku');
        } else {
          GameFeedback.cue('gomoku', 'reply');
        }
      } else if (room.moves.length < old.moves.length &&
          room.moves.isNotEmpty) {
        GameFeedback.cue('gomoku', 'undo');
      }
    }
    _room = room;
    _error = null;
  }

  bool _handleClosedRoom(GomokuReply reply) {
    if (reply.code != 'room_not_found' && reply.code != 'not_in_room') {
      return false;
    }
    _closed = true;
    _stopPolling();
    setState(() {
      _room = null;
      _error = S.tr('房间已关闭');
    });
    return true;
  }

  Future<void> _poll() async {
    if (_polling || _busy || _left || _closed || !_foreground) return;
    final epoch = _requestEpoch;
    _polling = true;
    try {
      final reply = await widget.service.room(widget.code);
      if (!mounted || _left || epoch != _requestEpoch) return;
      final room = reply.room;
      if (reply.ok && room != null) {
        if (room.me == null) {
          _handleClosedRoom(const GomokuReply(ok: false, code: 'not_in_room'));
          return;
        }
        setState(() => _applyRoom(room));
      } else if (!_handleClosedRoom(reply)) {
        setState(() => _error = S.tr('连接中断，正在重连…'));
      }
    } catch (_) {
      if (mounted && !_left && epoch == _requestEpoch) {
        setState(() => _error = S.tr('连接中断，正在重连…'));
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _act(Future<GomokuReply> Function() action) async {
    if (!_canAct) return;
    GameFeedback.prepare('gomoku');
    // 已发出的查询可能早于本次操作，不能用它覆盖操作结果。
    _requestEpoch++;
    setState(() => _busy = true);
    try {
      final reply = await action();
      if (!mounted || _left) return;
      final room = reply.room;
      if (reply.ok && room != null) {
        setState(() => _applyRoom(room));
      } else if (!_handleClosedRoom(reply)) {
        if (reply.code == 'network_error') {
          setState(() => _error = S.tr('连接中断，正在重连…'));
        } else {
          _snack(S.tr(reply.message));
        }
      }
    } catch (_) {
      if (mounted && !_left) {
        setState(() => _error = S.tr('连接中断，正在重连…'));
      }
    } finally {
      if (mounted && !_left) {
        setState(() => _busy = false);
        unawaited(_poll());
      }
    }
  }

  Future<void> _leave() async {
    try {
      await widget.service.leave(widget.code);
    } catch (_) {
      // 页面退出后由控制端清理失去心跳的房间。
    }
  }

  Future<void> _leaveAndPop() async {
    if (_left) return;
    setState(() => _left = true);
    _stopPolling();
    if (!_closed) {
      await _leave().timeout(const Duration(seconds: 3), onTimeout: () {});
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyCode() async {
    final code = _room?.code ?? widget.code;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) _snack(S.tr('房间码已复制'));
    } catch (_) {
      if (mounted) _snack(S.tr('复制失败，请重试'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_leaveAndPop());
        },
        child: StyledPageScaffold(
          appBar: AppBar(
            centerTitle: true,
            title: Text(
              room?.official == true
                  ? S.tr('官方公开房间')
                  : S.trArgs('房间 {code}', {'code': widget.code}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (room != null && !room.isWaiting)
                const GameFeedback('gomoku', inMatch: true),
              if (room != null && room.isFinished && room.moves.isNotEmpty)
                IconButton(
                    tooltip: '棋局复盘',
                    onPressed: () => reviewBoard(context, room.board),
                    icon: const Icon(Icons.history)),
              if (room != null && !room.isWaiting)
                IconButton(
                  tooltip: S.tr('复制房间码'),
                  onPressed: _copyCode,
                  icon: const Icon(Icons.copy_rounded),
                ),
              IconButton(
                tooltip: S.tr('离开房间'),
                onPressed: _left ? null : _leaveAndPop,
                icon: _left
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.logout_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: room == null
                ? _buildPlaceholder(context)
                : Column(
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                          child: Text(_error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.warningColor)),
                        ),
                      Expanded(child: _buildRoom(context, room)),
                    ],
                  ),
          ),
        ));
  }

  Widget _buildPlaceholder(BuildContext context) {
    if (_error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DeerArt(_closed ? EmptyArtVariant.game : EmptyArtVariant.offline),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.textSecondary),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _closed ? _leaveAndPop : _poll,
              child: Text(S.tr(_closed ? '返回大厅' : '重试')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoom(BuildContext context, GomokuRoom room) {
    if (room.isWaiting) return _buildWaiting(context, room);
    return _buildGame(context, room);
  }

  Widget _buildWaiting(BuildContext context, GomokuRoom room) {
    final me = room.me;
    final canStart =
        room.isFull && room.players.every((p) => p.ready && p.online);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
      children: [
        _CodeCard(
          room: room,
          onCopy: _copyCode,
        ),
        const SizedBox(height: 16),
        Text(
          S.trArgs('玩家（{n}/2）', {'n': room.players.length}),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: context.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        _PlayerSlot(room: room, seat: GomokuBoard.black),
        const SizedBox(height: 10),
        _PlayerSlot(room: room, seat: GomokuBoard.white),
        const SizedBox(height: 18),
        if (me != null)
          GomokuActions(
            first: OutlinedButton.icon(
              style: GomokuActions.style,
              onPressed: !_canAct
                  ? null
                  : () => _act(
                      () => widget.service.setReady(widget.code, !me.ready)),
              icon: Icon(
                  me.ready
                      ? Icons.check_circle_outline_rounded
                      : Icons.timer_outlined,
                  size: 18),
              label: Text(me.ready ? S.tr('取消准备') : S.tr('准备')),
            ),
            second: !me.host
                ? null
                : FilledButton.icon(
                    style: GomokuActions.style,
                    onPressed: !_canAct || !canStart
                        ? null
                        : () => _act(() => widget.service.start(widget.code)),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(S.tr('开始对局')),
                  ),
          ),
        if (me != null && me.host && !canStart)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              !room.isFull
                  ? S.tr('等第二位玩家加入')
                  : room.players.any((p) => !p.online)
                      ? S.tr('对手暂时离线')
                      : S.tr('等双方都准备后就能开始'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: context.textTertiary),
            ),
          ),
      ],
    );
  }

  Widget _buildGame(BuildContext context, GomokuRoom room) {
    final board = room.board;
    final mySeat = room.me?.seat ?? 0;
    final canPlay = room.isPlaying && mySeat == room.turn && _canAct;
    final opponent = room.players.where((p) => p.seat != mySeat).firstOrNull;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: _TurnCard(room: room, mySeat: mySeat),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: AspectRatio(
                aspectRatio: 1,
                child: GomokuBoardView(
                  board: board,
                  enabled: canPlay,
                  onTap: (x, y) {
                    if (board.at(x, y) != GomokuBoard.empty) return;
                    _act(() => widget.service.move(widget.code, x, y));
                  },
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: _buildGameFooter(context, room, opponent),
        ),
      ],
    );
  }

  Widget _buildGameFooter(
    BuildContext context,
    GomokuRoom room,
    GomokuPlayer? opponent,
  ) {
    final me = room.me;
    if (room.isFinished) {
      if (opponent == null) {
        return Wrap(
          spacing: 12,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(S.tr(room.official ? '等待新玩家加入' : '对手已离开')),
            TextButton(onPressed: _leaveAndPop, child: Text(S.tr('返回大厅'))),
          ],
        );
      }
      if (me?.host == true) {
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: !_canAct || !opponent.online
                ? null
                : () => _act(() => widget.service.restart(widget.code)),
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: Text(S.tr('再来一局')),
          ),
        );
      }
      return Text(
        S.tr('等待房主再来一局'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: context.textSecondary),
      );
    }
    return Text(
      opponent?.online == false
          ? S.tr('对手暂时离线')
          : S.trArgs('你执{color} · 对手：{name}', {
              'color': me?.seat == GomokuBoard.black ? S.tr('黑') : S.tr('白'),
              'name': opponent == null
                  ? S.tr('等待加入')
                  : numberedPlayerLabel(opponent.nickname,
                      fallback: S.tr(
                          opponent.seat == GomokuBoard.black ? '黑棋' : '白棋')),
            }),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, color: context.textSecondary),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.room,
    required this.onCopy,
  });

  final GomokuRoom room;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                S.tr('房间码'),
                style: TextStyle(fontSize: 12, color: context.textSecondary),
              ),
              const Spacer(),
              if (room.hasPassword)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: context.subtleFill,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_rounded,
                          size: 12, color: context.textSecondary),
                      const SizedBox(width: 3),
                      Text(
                        S.tr('已设密码'),
                        style: TextStyle(
                          fontSize: 11,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      room.code,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 6,
                        color: context.textPrimary,
                      ),
                    )),
              ),
              IconButton(
                onPressed: onCopy,
                tooltip: S.tr('复制房间码'),
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
          ),
          Text(
            S.tr(room.official
                ? '公开房间无需密码，掉线后保留座位 2 分钟。'
                : '把房间码发给朋友，或让他们在大厅找到这个房间。'),
            style: TextStyle(fontSize: 12, color: context.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _PlayerSlot extends StatelessWidget {
  const _PlayerSlot({required this.room, required this.seat});

  final GomokuRoom room;
  final int seat;

  GomokuPlayer? get _player {
    for (final player in room.players) {
      if (player.seat == seat) return player;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final colorName = seat == GomokuBoard.black ? S.tr('黑棋') : S.tr('白棋');
    if (player == null) {
      return Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: context.borderColor,
            style: BorderStyle.solid,
          ),
        ),
        child: Row(
          children: [
            _StoneCircle(seat: seat, size: 26, faded: true),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                S.trArgs('等待玩家加入（{color}）', {'color': colorName}),
                style: TextStyle(fontSize: 13, color: context.textTertiary),
              ),
            ),
          ],
        ),
      );
    }
    final isMe = room.me?.seat == player.seat;
    return AppCard(
      radius: AppTheme.radiusMd,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          _StoneCircle(seat: seat, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        numberedPlayerLabel(player.nickname,
                            fallback: colorName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                    if (player.host)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(Icons.workspace_premium_rounded,
                            size: 15, color: context.warningColor),
                      ),
                    if (isMe)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          S.tr('（你）'),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.textTertiary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$colorName · ${player.online ? S.tr('在线') : S.tr('离线')}',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: player.ready
                  ? context.successColor.withValues(alpha: 0.12)
                  : context.subtleFill,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              player.ready ? S.tr('已准备') : S.tr('未准备'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color:
                    player.ready ? context.successColor : context.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoneCircle extends StatelessWidget {
  const _StoneCircle({
    required this.seat,
    required this.size,
    this.faded = false,
  });

  final int seat;
  final double size;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final isBlack = seat == GomokuBoard.black;
    return Opacity(
      opacity: faded ? 0.4 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isBlack ? const Color(0xFF1B1B1B) : const Color(0xFFF2EFE6),
          border: Border.all(
            color: isBlack ? Colors.white24 : const Color(0xFFBDB7A7),
            width: 1,
          ),
        ),
      ),
    );
  }
}

class _TurnCard extends StatelessWidget {
  const _TurnCard({required this.room, required this.mySeat});

  final GomokuRoom room;
  final int mySeat;

  @override
  Widget build(BuildContext context) {
    final finished = room.isFinished;
    final winner = room.winner;
    final String text;
    final Color color;
    if (finished) {
      if (winner == GomokuBoard.draw) {
        text = S.tr('平局');
        color = context.warningColor;
      } else if (winner == mySeat) {
        text = S.tr('你赢了');
        color = context.successColor;
      } else {
        text = S.tr('对手获胜');
        color = context.dangerColor;
      }
    } else {
      text = room.turn == mySeat ? S.tr('轮到你落子') : S.tr('等待对手落子');
      color = context.textPrimary;
    }
    final seat = finished ? winner : room.turn;
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          if (seat == GomokuBoard.black || seat == GomokuBoard.white)
            _StoneCircle(seat: seat, size: 18),
          if (seat == GomokuBoard.black || seat == GomokuBoard.white)
            const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          Text(
            S.trArgs('第 {n} 手', {'n': room.moves.length}),
            style: TextStyle(fontSize: 12, color: context.textTertiary),
          ),
        ],
      ),
    );
  }
}
