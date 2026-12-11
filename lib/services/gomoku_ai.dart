import '../models/gomoku.dart';

/// 单人模式的电脑对手：一步启发式搜索。
///
/// 不做 minimax 的原因：15×15 上每一步都要重算整盘，手机上很容易掉帧；
/// 而这个「先看自己能不能赢 → 再看对手能不能赢 → 再按棋型打分」的策略
/// 已经能挡住大部分低级失误，足够当休闲对手。
class GomokuAi {
  GomokuAi._();

  static const int _winScore = 10000000;
  static const _directions = [(1, 0), (0, 1), (1, 1), (1, -1)];

  /// 给 [seat] 选一手。棋盘为空时直接下天元。
  static GomokuMove? choose(GomokuBoard board, int seat) {
    if (board.finished) return null;
    final opponent =
        seat == GomokuBoard.black ? GomokuBoard.white : GomokuBoard.black;
    final candidates = _candidates(board);
    if (candidates.isEmpty) return null;

    // 1. 自己能赢就赢。
    for (final (x, y) in candidates) {
      if (board.isWinningMove(x, y, seat)) return GomokuMove(x, y, seat);
    }

    // 2. 对手下一手能赢就堵；多个威胁时选自己价值最高的那个点。
    final blocks = [
      for (final (x, y) in candidates)
        if (board.isWinningMove(x, y, opponent)) (x, y),
    ];
    if (blocks.isNotEmpty) {
      final (x, y) = _bestOf(board, blocks, seat, opponent);
      return GomokuMove(x, y, seat);
    }

    // 3. 普通局面：进攻分 + 0.9 × 防守分，略微偏向中心。
    final (x, y) = _bestOf(board, candidates, seat, opponent);
    return GomokuMove(x, y, seat);
  }

  static (int, int) _bestOf(
    GomokuBoard board,
    List<(int, int)> points,
    int seat,
    int opponent,
  ) {
    final center = (board.size - 1) / 2;
    var best = points.first;
    var bestValue = double.negativeInfinity;
    for (final (x, y) in points) {
      final attack = _shapeScore(board, x, y, seat);
      final defense = _shapeScore(board, x, y, opponent);
      final distance = (x - center).abs() + (y - center).abs();
      final value = attack + defense * 0.9 - distance * 0.5;
      if (value > bestValue) {
        bestValue = value;
        best = (x, y);
      }
    }
    return best;
  }

  /// 离已有棋子两格以内的空点；开局空盘时给天元。
  static List<(int, int)> _candidates(GomokuBoard board) {
    if (board.history.isEmpty) {
      final c = board.size ~/ 2;
      return [(c, c)];
    }
    final seen = <(int, int)>{};
    for (final move in board.history) {
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          final x = move.x + dx;
          final y = move.y + dy;
          if (board.inside(x, y) && board.at(x, y) == GomokuBoard.empty) {
            seen.add((x, y));
          }
        }
      }
    }
    return seen.toList();
  }

  /// 棋型分：四个方向上的连子数 × 活头数。
  static int _shapeScore(GomokuBoard board, int x, int y, int seat) {
    var total = 0;
    for (final (dx, dy) in _directions) {
      final forward = _run(board, x, y, dx, dy, seat);
      final backward = _run(board, x, y, -dx, -dy, seat);
      final count = 1 + forward.$1 + backward.$1;
      final openEnds = (forward.$2 ? 1 : 0) + (backward.$2 ? 1 : 0);
      if (count >= 5) return _winScore;
      total += switch (count) {
        4 => openEnds == 2 ? 500000 : (openEnds == 1 ? 50000 : 0),
        3 => openEnds == 2 ? 20000 : (openEnds == 1 ? 2000 : 0),
        2 => openEnds == 2 ? 800 : (openEnds == 1 ? 80 : 0),
        _ => openEnds == 2 ? 20 : (openEnds == 1 ? 4 : 0),
      };
    }
    if (board.history.length >= 3) {
      final threats = _winningExtensions(board, x, y, seat);
      if (threats >= 2) return total + 1100000;
      if (threats == 1) return total + 50000;
    }
    return total;
  }

  /// 扫描经过候选点的五格区间，找出落该子之后下一手能获胜的空点。
  /// 用同一个集合合并相邻区间，避免把一个空点误判为双威胁。
  static int _winningExtensions(GomokuBoard board, int x, int y, int seat) {
    final winning = <(int, int)>{};
    for (final (dx, dy) in _directions) {
      for (var start = -4; start <= 0; start++) {
        if (!board.inside(x + start * dx, y + start * dy) ||
            !board.inside(x + (start + 4) * dx, y + (start + 4) * dy)) {
          continue;
        }
        (int, int)? empty;
        var stones = 1; // 候选点视为已经落子。
        for (var i = start; i < start + 5; i++) {
          if (i == 0) continue;
          final point = (x + i * dx, y + i * dy);
          final stone = board.at(point.$1, point.$2);
          if (stone == seat) {
            stones++;
          } else if (stone == GomokuBoard.empty && empty == null) {
            empty = point;
          } else {
            break;
          }
        }
        if (stones == 4 && empty != null) {
          winning.add(empty);
          if (winning.length == 2) return 2;
        }
      }
    }
    return winning.length;
  }

  /// 从 (x,y) 出发、把 (x,y) 当成 [seat] 的棋子，沿一个方向数连子与活头。
  static (int, bool) _run(
    GomokuBoard board,
    int x,
    int y,
    int dx,
    int dy,
    int seat,
  ) {
    var count = 0;
    var nx = x + dx;
    var ny = y + dy;
    while (board.inside(nx, ny) && board.at(nx, ny) == seat) {
      count++;
      nx += dx;
      ny += dy;
    }
    final open = board.inside(nx, ny) && board.at(nx, ny) == GomokuBoard.empty;
    return (count, open);
  }
}
