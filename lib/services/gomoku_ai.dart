import 'dart:math' as math;

import '../models/gomoku.dart';

enum GomokuDifficulty {
  easy('简单', '练习连五和基本防守'),
  beginner('入门', '识别活三与双重威胁'),
  master('大师', '提前推演双方的应对');

  const GomokuDifficulty(this.label, this.description);

  final String label;
  final String description;
}

/// 单人对手。所有难度共享立即成五和必防判断。
class GomokuAi {
  GomokuAi._();

  static const int _winScore = 10000000;
  static const double _mateScore = 100000000;
  static const int _masterRootLimit = 8;
  static const _directions = [(1, 0), (0, 1), (1, 1), (1, -1)];

  /// 给 [seat] 选一手。棋盘为空时直接下天元。
  static GomokuMove? choose(
    GomokuBoard board,
    int seat, {
    GomokuDifficulty difficulty = GomokuDifficulty.beginner,
  }) {
    if (board.finished) return null;
    final opponent =
        seat == GomokuBoard.black ? GomokuBoard.white : GomokuBoard.black;
    final candidates = _candidates(board);
    if (candidates.isEmpty) return null;

    // 1. 自己能赢就赢。
    for (final (x, y) in candidates) {
      if (board.isWinningMove(x, y, seat)) return GomokuMove(x, y, seat);
    }

    // 多个必堵点无法同时封住时，用当前档位的棋型评估选择。
    final blocks = _winningPoints(board, candidates, opponent);
    final easy = difficulty == GomokuDifficulty.easy;
    final (x, y) = switch (difficulty) {
      GomokuDifficulty.easy when blocks.isEmpty && candidates.length > 1 =>
        _casualMove(board, candidates, seat, opponent),
      GomokuDifficulty.master when blocks.isEmpty && candidates.length > 1 =>
        _masterMove(board, candidates, seat, opponent),
      _ => _bestOf(board, blocks.isEmpty ? candidates : blocks, seat, opponent,
          easy: easy),
    };
    return GomokuMove(x, y, seat);
  }

  static List<(int, int)> _winningPoints(
          GomokuBoard board, List<(int, int)> points, int seat) =>
      [
        for (final (x, y) in points)
          if (board.isWinningMove(x, y, seat)) (x, y),
      ];

  static (int, int) _masterMove(
      GomokuBoard board, List<(int, int)> points, int seat, int opponent) {
    final scratch = GomokuBoard.fromMoves(board.size, board.history);
    var bestScore = double.negativeInfinity;
    var best = points.first;
    for (final (x, y)
        in _ordered(board, points, seat, opponent).take(_masterRootLimit)) {
      scratch.place(x, y, seat);
      final score = -_search(
          scratch, opponent, seat, 2, double.negativeInfinity, -bestScore);
      scratch.undo();
      if (score > bestScore) {
        bestScore = score;
        best = (x, y);
      }
    }
    return best;
  }

  /// 三层有限宽度搜索。即时胜点、必堵点优先于排序后的普通候选。
  static double _search(GomokuBoard board, int seat, int opponent, int depth,
      double alpha, double beta) {
    if (board.finished) {
      return board.winner == GomokuBoard.draw ? 0 : -_mateScore - depth;
    }
    final points = _candidates(board);
    if (points.any((point) => board.isWinningMove(point.$1, point.$2, seat))) {
      return _mateScore + depth;
    }
    final blocks = _winningPoints(board, points, opponent);
    if (blocks.length > 1) return -_mateScore - depth + 1;
    if (depth == 0) {
      if (blocks.isEmpty) return _positionValue(board, points, seat, opponent);
      final (x, y) = blocks.single;
      board.place(x, y, seat);
      final value = board.finished
          ? 0.0
          : -_positionValue(board, _candidates(board), opponent, seat);
      board.undo();
      return value;
    }
    final moves = blocks.isNotEmpty
        ? blocks
        : _ordered(board, points, seat, opponent).take(depth == 2 ? 5 : 4);
    var best = double.negativeInfinity;
    var lower = alpha;
    for (final (x, y) in moves) {
      board.place(x, y, seat);
      final value = -_search(board, opponent, seat, depth - 1, -beta, -lower);
      board.undo();
      best = math.max(best, value);
      lower = math.max(lower, best);
      if (lower >= beta) break;
    }
    return best;
  }

  static (int, int) _casualMove(
      GomokuBoard board, List<(int, int)> points, int seat, int opponent) {
    final ranked = _rank(board, points, seat, opponent, easy: true);
    final best = ranked.first.$2;
    final cutoff = best > 0 ? best * 0.16 : best;
    final reasonable =
        ranked.take(6).takeWhile((entry) => entry.$2 >= cutoff).toList();
    // 以最近的落子为种子选取合理的一手，便于复现棋局。
    var seed = board.history.length;
    for (final move in board.history.reversed.take(6)) {
      seed =
          (seed * 31 + move.x + move.y * board.size + move.seat) & 0x7fffffff;
    }
    return reasonable[math.Random(seed).nextInt(reasonable.length)].$1;
  }

  static Iterable<(int, int)> _ordered(
          GomokuBoard board, List<(int, int)> points, int seat, int opponent) =>
      _rank(board, points, seat, opponent, easy: false)
          .map((entry) => entry.$1);

  static List<((int, int), double)> _rank(
          GomokuBoard board, List<(int, int)> points, int seat, int opponent,
          {required bool easy}) =>
      [
        for (final point in points)
          (point, _pointValue(board, point, seat, opponent, easy: easy)),
      ]..sort((a, b) => b.$2.compareTo(a.$2));

  static double _positionValue(
      GomokuBoard board, List<(int, int)> points, int seat, int opponent) {
    var own = 0;
    var other = 0;
    for (final (x, y) in points) {
      own = math.max(own, _shapeScore(board, x, y, seat));
      other = math.max(other, _shapeScore(board, x, y, opponent));
    }
    return (own - other).toDouble();
  }

  static (int, int) _bestOf(
    GomokuBoard board,
    List<(int, int)> points,
    int seat,
    int opponent, {
    required bool easy,
  }) {
    var best = points.first;
    var bestValue = double.negativeInfinity;
    for (final point in points) {
      final value = _pointValue(board, point, seat, opponent, easy: easy);
      if (value > bestValue) {
        bestValue = value;
        best = point;
      }
    }
    return best;
  }

  static double _pointValue(
    GomokuBoard board,
    (int, int) point,
    int seat,
    int opponent, {
    required bool easy,
  }) {
    final (x, y) = point;
    final attack = _shapeScore(board, x, y, seat, extensions: !easy);
    final defense = _shapeScore(board, x, y, opponent, extensions: !easy);
    final center = (board.size - 1) / 2;
    final distance = (x - center).abs() + (y - center).abs();
    return attack + defense * (easy ? 0.28 : 0.9) - distance * 0.5;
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
  static int _shapeScore(GomokuBoard board, int x, int y, int seat,
      {bool extensions = true}) {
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
    if (extensions && board.history.length >= 3) {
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
