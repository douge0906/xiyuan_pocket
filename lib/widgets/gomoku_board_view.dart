import 'game_feedback.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../models/gomoku.dart';
import '../theme/app_theme.dart';

/// 五子棋棋盘：只负责画和把点击换算成坐标，不持有任何对局状态。
///
/// 单人页与联机页共用同一块棋盘；是否可点由调用方通过 [enabled] 控制。
class GomokuBoardView extends StatelessWidget {
  const GomokuBoardView({
    super.key,
    required this.board,
    this.onTap,
    this.enabled = true,
  });

  final GomokuBoard board;
  final void Function(int x, int y)? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final colors = _BoardColors(
      background: isDark ? const Color(0xFF242422) : const Color(0xFFF5F1E6),
      grid: isDark ? const Color(0xFF6B665C) : const Color(0xFF9A8F78),
      accent: const Color(0xFFE34B38),
      shadow: isDark ? Colors.black54 : Colors.black26,
    );
    return LayoutBuilder(builder: (context, constraints) {
      final side = constraints.biggest.shortestSide;
      final geometry = _BoardGeometry(side, board.size);
      return SizedBox.square(
        dimension: side,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: enabled && onTap != null
              ? (details) {
                  final point = geometry.hitTest(details.localPosition);
                  if (point != null) onTap!(point.$1, point.$2);
                }
              : null,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(board.history.length),
            duration: !GameFeedback.motion('gomoku') ||
                    MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            tween: Tween(begin: 1.65, end: 1),
            builder: (_, scale, child) => CustomPaint(
                painter: _BoardPainter(
              board: board,
              scale: scale,
              geometry: geometry,
              colors: colors,
            )),
          ),
        ),
      );
    });
  }
}

class _BoardColors {
  const _BoardColors({
    required this.background,
    required this.grid,
    required this.accent,
    required this.shadow,
  });

  final Color background;
  final Color grid;
  final Color accent;
  final Color shadow;
}

class _BoardGeometry {
  _BoardGeometry(this.side, this.count)
      : padding = side * 0.055,
        spacing = (side - side * 0.11) / (count - 1),
        radius = (side - side * 0.11) / (count - 1) * 0.42;

  final double side;
  final int count;
  final double padding;
  final double spacing;
  final double radius;

  Offset center(int x, int y) {
    return Offset(padding + x * spacing, padding + y * spacing);
  }

  (int, int)? hitTest(Offset position) {
    final x = ((position.dx - padding) / spacing).round();
    final y = ((position.dy - padding) / spacing).round();
    if (x < 0 || y < 0 || x >= count || y >= count) return null;
    // 只有点在交叉点附近才算落子，避免点到格子里也误触。
    if ((center(x, y) - position).distance > spacing * 0.72) return null;
    return (x, y);
  }
}

class _BoardPainter extends CustomPainter {
  final double scale;
  _BoardPainter({
    required this.scale,
    required this.board,
    required this.geometry,
    required this.colors,
  }) : position = [for (final m in board.history) (m.x, m.y, m.seat)];

  final GomokuBoard board;
  final _BoardGeometry geometry;
  final _BoardColors colors;
  final List<(int, int, int)> position;

  @override
  void paint(Canvas canvas, Size size) {
    final side = geometry.side;
    final rect = Rect.fromLTWH(0, 0, side, side);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(14)),
      Paint()..color = colors.background,
    );

    final gridPaint = Paint()
      ..color = colors.grid.withValues(alpha: 0.75)
      ..strokeWidth = 1;

    for (var i = 0; i < board.size; i++) {
      final start = geometry.center(0, i);
      final end = geometry.center(board.size - 1, i);
      canvas.drawLine(start, end, gridPaint);
      final top = geometry.center(i, 0);
      final bottom = geometry.center(i, board.size - 1);
      canvas.drawLine(top, bottom, gridPaint);
    }

    // 15 路棋盘的四角星位和天元。
    final starPaint = Paint()..color = colors.grid;
    final middle = board.size ~/ 2;
    canvas.drawCircle(geometry.center(middle, middle), 2.4, starPaint);
    if (board.size >= 11) {
      for (final x in [3, board.size - 4]) {
        for (final y in [3, board.size - 4]) {
          canvas.drawCircle(geometry.center(x, y), 2.4, starPaint);
        }
      }
    }

    final winning = _winningPoints();
    for (var y = 0; y < board.size; y++) {
      for (var x = 0; x < board.size; x++) {
        final seat = board.at(x, y);
        if (seat == GomokuBoard.empty) continue;
        _drawStone(canvas, geometry.center(x, y), seat,
            highlight: winning.contains((x, y)));
      }
    }

    final last = board.lastMove;
    if (last != null && !winning.contains((last.x, last.y))) {
      final center = geometry.center(last.x, last.y);
      canvas.drawCircle(center, geometry.radius * scale * 0.41,
          Paint()..color = Colors.white);
      canvas.drawCircle(
        center,
        geometry.radius * scale * 0.30,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.fill,
      );
    }
  }

  void _drawStone(
    Canvas canvas,
    Offset center,
    int seat, {
    bool highlight = false,
  }) {
    final radius = geometry.radius;
    canvas.drawCircle(
      center.translate(0, 1.2),
      radius,
      Paint()
        ..color = colors.shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );

    if (seat == GomokuBoard.black) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.35),
            colors: [Color(0xFF5A5A5A), Color(0xFF1B1B1B)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
      if (colors.background.computeLuminance() < 0.2) {
        canvas.drawCircle(
            center,
            radius,
            Paint()
              ..color = Colors.white38
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.9);
      }
    } else {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.35),
            colors: [Color(0xFFFFFFFF), Color(0xFFE2DED2)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = const Color(0xFFC8C3B5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }

    if (highlight) {
      canvas.drawCircle(center, radius * 0.55, Paint()..color = Colors.white);
      canvas.drawCircle(
        center,
        radius * 0.45,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.fill,
      );
    }
  }

  /// 终局时把连成五子（或更多）的那条线标出来。
  Set<(int, int)> _winningPoints() {
    final seat = board.winner;
    final last = board.lastMove;
    if (seat != GomokuBoard.black && seat != GomokuBoard.white) return {};
    if (last == null) return {};
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      final line = <(int, int)>[(last.x, last.y)];
      for (final sign in const [1, -1]) {
        var nx = last.x + dx * sign;
        var ny = last.y + dy * sign;
        while (board.inside(nx, ny) && board.at(nx, ny) == seat) {
          line.add((nx, ny));
          nx += dx * sign;
          ny += dy * sign;
        }
      }
      if (line.length >= 5) return line.toSet();
    }
    return {};
  }

  @override
  bool shouldRepaint(_BoardPainter oldDelegate) {
    return scale != oldDelegate.scale ||
        !listEquals(oldDelegate.position, position) ||
        oldDelegate.geometry.count != geometry.count ||
        oldDelegate.geometry.side != geometry.side ||
        oldDelegate.colors.background != colors.background;
  }
}
