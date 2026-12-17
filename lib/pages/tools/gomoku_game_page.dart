import '../../widgets/gomoku_replay.dart';
import '../../widgets/game_feedback.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/gomoku.dart';
import '../../services/app_locale.dart';
import '../../services/gomoku_ai.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/entry_dialog.dart';
import '../../widgets/gomoku_board_view.dart';

/// 单人模式始终黑棋先行，玩家可选执黑或执白。
class GomokuGamePage extends StatefulWidget {
  const GomokuGamePage({
    super.key,
    this.difficulty = GomokuDifficulty.beginner,
    this.playerSeat = GomokuBoard.black,
  }) : assert(
            playerSeat == GomokuBoard.black || playerSeat == GomokuBoard.white);

  final int playerSeat;

  final GomokuDifficulty difficulty;

  @override
  State<GomokuGamePage> createState() => _GomokuGamePageState();
}

class _GomokuGamePageState extends State<GomokuGamePage> {
  int get _playerSeat => widget.playerSeat;
  int get _aiSeat =>
      _playerSeat == GomokuBoard.black ? GomokuBoard.white : GomokuBoard.black;

  // 只撤回玩家的整轮，电脑的开局黑子不允许单独撤销。
  bool get _canUndo =>
      _board.history.length > (_playerSeat == GomokuBoard.white ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _openBoard();
  }

  void _openBoard() {
    if (_aiSeat == GomokuBoard.black) {
      final center = _board.size ~/ 2;
      _board.place(center, center, _aiSeat);
    }
  }

  final GomokuBoard _board = GomokuBoard();
  Timer? _aiTimer;
  bool _thinking = false;
  int _aiGeneration = 0;

  int get _turn =>
      _board.history.length.isEven ? GomokuBoard.black : GomokuBoard.white;

  bool get _myTurn => !_thinking && !_board.finished && _turn == _playerSeat;

  void _onTap(int x, int y) {
    if (!_myTurn) return;
    if (!_board.place(x, y, _playerSeat)) return;
    GameFeedback.prepare('gomoku');
    if (_board.finished) {
      GameFeedback.cue(
          'gomoku', _board.winner == GomokuBoard.draw ? 'draw' : 'win',
          touch: true);
    } else {
      GameFeedback.play('gomoku');
    }
    if (!_board.finished) {
      _thinking = true;
      _aiTimer = Timer(const Duration(milliseconds: 320), _aiMove);
    }
    setState(() {});
  }

  Future<void> _aiMove() async {
    _aiTimer = null;
    final generation = _aiGeneration;
    GomokuMove? move;
    if (widget.difficulty == GomokuDifficulty.master) {
      final snapshot =
          (_board.size, List<GomokuMove>.of(_board.history), _aiSeat);
      try {
        move = await compute(_computeMasterMove, snapshot);
      } catch (error) {
        if (!mounted || generation != _aiGeneration) return;
        debugPrint('[Gomoku] Master search failed: $error');
        move = GomokuAi.choose(_board, _aiSeat);
      }
    } else {
      move = GomokuAi.choose(_board, _aiSeat, difficulty: widget.difficulty);
    }
    if (!mounted || generation != _aiGeneration) return;
    setState(() {
      _thinking = false;
      if (move != null && _board.place(move.x, move.y, _aiSeat)) {
        GameFeedback.cue(
            'gomoku',
            _board.finished
                ? (_board.winner == GomokuBoard.draw ? 'draw' : 'lose')
                : 'reply');
      }
    });
  }

  static GomokuMove? _computeMasterMove((int, List<GomokuMove>, int) state) =>
      GomokuAi.choose(GomokuBoard.fromMoves(state.$1, state.$2), state.$3,
          difficulty: GomokuDifficulty.master);

  void _cancelAi() {
    _aiGeneration++;
    _aiTimer?.cancel();
    _aiTimer = null;
    _thinking = false;
  }

  void _undo() {
    if (!_canUndo) return;
    GameFeedback.cue('gomoku', 'undo', touch: true);
    setState(() {
      _cancelAi();
      _board.undo();
      if (_turn != _playerSeat) _board.undo();
    });
  }

  void _restart() {
    setState(() {
      _cancelAi();
      _board.reset();
      _openBoard();
    });
  }

  Future<void> _requestRestart() async {
    if (!_board.finished) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => EntryDialog(
          title: S.tr('重新开始'),
          action: S.tr('重新开始'),
          onSave: () => Navigator.of(dialog).pop(true),
          children: [Text(S.tr('当前棋局将结束。'))],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    _restart();
  }

  @override
  void dispose() {
    _cancelAi();
    super.dispose();
  }

  String get _statusText {
    if (_board.winner == GomokuBoard.draw) return S.tr('平局');
    if (_board.winner == _playerSeat) return S.tr('你赢了');
    if (_board.winner == _aiSeat) return S.tr('电脑赢了');
    if (_thinking) return S.tr('电脑思考中…');
    return S.tr('轮到你了');
  }

  Color _statusColor(BuildContext context) {
    if (_board.winner == _playerSeat) return context.successColor;
    if (_board.winner == _aiSeat) return context.dangerColor;
    if (_board.winner == GomokuBoard.draw) return context.warningColor;
    return context.textPrimary;
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: FittedBox(fit: BoxFit.scaleDown, child: Text(S.tr('单人模式'))),
        actions: [
          const GameFeedback('gomoku', inMatch: true),
          IconButton(
            tooltip: S.tr('撤回'),
            onPressed: _canUndo ? _undo : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: S.tr('重新开始'),
            onPressed: _canUndo ? _requestRestart : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: AppCard(
                radius: AppTheme.radiusLg,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    if (_board.winner != GomokuBoard.draw) ...[
                      _StoneDot(
                          seat: _board.finished ? _board.winner : _turn,
                          size: 18),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        _statusText,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _statusColor(context),
                        ),
                      ),
                    ),
                    Text(
                      S.trArgs('第 {n} 手', {'n': _board.history.length}),
                      style: TextStyle(
                        fontSize: 12,
                        color: context.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: GomokuBoardView(
                      board: _board,
                      enabled: _myTurn,
                      onTap: _onTap,
                    ),
                  ),
                ),
              ),
            ),
            if (_board.finished)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _restart,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(S.tr('再来一局')),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_board.history.isNotEmpty)
                    IconButton(
                        tooltip: '棋局复盘',
                        icon: const Icon(Icons.history_rounded),
                        onPressed: () => reviewBoard(context, _board)),
                  _StoneDot(seat: _playerSeat, size: 12),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      S.trArgs(
                          _playerSeat == GomokuBoard.black
                              ? '你执黑先行 · {difficulty}'
                              : '你执白后手 · {difficulty}',
                          {
                            'difficulty': S.tr(widget.difficulty.label),
                          }),
                      style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoneDot extends StatelessWidget {
  const _StoneDot({required this.seat, required this.size});

  final int seat;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isBlack = seat == GomokuBoard.black;
    return Container(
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
    );
  }
}
