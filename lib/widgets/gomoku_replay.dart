import 'package:flutter/material.dart';
import '../models/gomoku.dart';
import 'action_panel.dart';
import 'gomoku_board_view.dart';

/// 只在独立快照上回放，不改动原对局或触发在线请求。
Future<void> reviewBoard(BuildContext context, GomokuBoard board) async {
  final moves = List<GomokuMove>.of(board.history);
  int index = moves.length;
  if (moves.isEmpty) return;
  await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (c, refresh) {
            final snapshot =
                GomokuBoard.fromMoves(board.size, moves.take(index));
            final last = snapshot.lastMove;
            return ActionPanel(
                title: '棋局复盘',
                caption: '第 $index / ${moves.length} 手',
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AspectRatio(
                      aspectRatio: 1,
                      child: GomokuBoardView(board: snapshot, enabled: false)),
                  const SizedBox(height: 8),
                  Text(last == null
                      ? '开局'
                      : '${last.seat == GomokuBoard.black ? '黑棋' : '白棋'} · 第 ${last.x + 1} 列，第 ${last.y + 1} 行'),
                  Slider(
                      value: index.toDouble(),
                      min: 0,
                      max: moves.length.toDouble(),
                      divisions: moves.length,
                      onChanged: (v) => refresh(() => index = v.round())),
                  Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                            tooltip: '开局',
                            onPressed: index == 0
                                ? null
                                : () => refresh(() => index = 0),
                            icon: const Icon(Icons.first_page)),
                        IconButton(
                            tooltip: '上一手',
                            onPressed: index == 0
                                ? null
                                : () => refresh(() => index--),
                            icon: const Icon(Icons.chevron_left)),
                        IconButton(
                            tooltip: '下一手',
                            onPressed: index == moves.length
                                ? null
                                : () => refresh(() => index++),
                            icon: const Icon(Icons.chevron_right)),
                        IconButton(
                            tooltip: '最后一手',
                            onPressed: index == moves.length
                                ? null
                                : () => refresh(() => index = moves.length),
                            icon: const Icon(Icons.last_page))
                      ])
                ]));
          }));
}
