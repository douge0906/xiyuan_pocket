import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/gomoku.dart';
import '../../services/app_locale.dart';
import '../../services/gomoku_ai.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/gomoku_board_view.dart';

/// 单人模式：玩家执黑先行，电脑执白。
class GomokuGamePage extends StatefulWidget {
  const GomokuGamePage({super.key});

  @override
  State<GomokuGamePage> createState() => _GomokuGamePageState();
}

class _GomokuGamePageState extends State<GomokuGamePage> {
  static const int _playerSeat = GomokuBoard.black;
  static const int _aiSeat = GomokuBoard.white;

  final GomokuBoard _board = GomokuBoard();
  bool _thinking = false;

  int get _turn =>
      _board.history.length.isEven ? GomokuBoard.black : GomokuBoard.white;

  bool get _myTurn =>
      !_thinking && !_board.finished && _turn == _playerSeat;

  void _onTap(int x, int y) {
    if (!_myTurn) return;
    if (!_board.place(x, y, _playerSeat)) return;
    setState(() {});
    if (_board.finished) return;
    unawaited(_aiMove());
  }

  Future<void> _aiMove() async {
    setState(() => _thinking = true);
    // 留一点「思考」时间，否则棋子瞬间出现，看不出是谁下的。
    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (!mounted || _board.finished) {
      if (mounted) setState(() => _thinking = false);
      return;
    }
    final move = GomokuAi.choose(_board, _aiSeat);
    if (move != null) _board.place(move.x, move.y, _aiSeat);
    if (mounted) setState(() => _thinking = false);
  }

  void _undo() {
    if (_thinking || _board.history.isEmpty) return;
    _board.undo();
    if (_board.history.isNotEmpty && _board.lastMove?.seat == _aiSeat) {
      _board.undo();
    }
    setState(() {});
  }

  void _restart() {
    _board.reset();
    setState(() => _thinking = false);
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
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        centerTitle: true,
        title: Text(S.tr('单人模式')),
        actions: [
          IconButton(
            tooltip: S.tr('撤回'),
            onPressed: _undo,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: S.tr('重新开始'),
            onPressed: _restart,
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
                    _StoneDot(seat: _turn, size: 18),
                    const SizedBox(width: 10),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _StoneDot(seat: _playerSeat, size: 12),
                  const SizedBox(width: 6),
                  Text(
                    S.tr('你执黑先行'),
                    style: TextStyle(
                      fontSize: 12,
                      color: context.textSecondary,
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
