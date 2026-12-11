import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/gomoku.dart';
import 'package:xiyuan_pocket/services/gomoku_ai.dart';
import 'package:xiyuan_pocket/widgets/gomoku_board_view.dart';

void main() {
  group('GomokuBoard', () {
    test('空盘默认 15x15，坐标按 x=列 y=行', () {
      final board = GomokuBoard();
      expect(board.size, 15);
      expect(board.cells.length, 15);
      expect(board.cells.first.length, 15);
      expect(board.history, isEmpty);
      expect(board.winner, GomokuBoard.empty);
    });

    test('横向五连判胜', () {
      final board = GomokuBoard();
      for (var i = 0; i < 4; i++) {
        expect(board.place(3 + i, 7, GomokuBoard.black), isTrue);
      }
      expect(board.winner, GomokuBoard.empty);
      expect(board.isWinningMove(7, 7, GomokuBoard.black), isTrue);
      expect(board.place(7, 7, GomokuBoard.black), isTrue);
      expect(board.winner, GomokuBoard.black);
      expect(board.history.length, 5);
    });

    test('纵向与斜向五连判胜', () {
      final vertical = GomokuBoard();
      for (var i = 0; i < 5; i++) {
        vertical.place(2, 2 + i, GomokuBoard.white);
      }
      expect(vertical.winner, GomokuBoard.white);

      final diagonal = GomokuBoard();
      for (var i = 0; i < 5; i++) {
        diagonal.place(1 + i, 1 + i, GomokuBoard.black);
      }
      expect(diagonal.winner, GomokuBoard.black);

      final antiDiagonal = GomokuBoard();
      for (var i = 0; i < 5; i++) {
        antiDiagonal.place(10 - i, 2 + i, GomokuBoard.white);
      }
      expect(antiDiagonal.winner, GomokuBoard.white);
    });

    test('占用格不能再落子，越界返回 false', () {
      final board = GomokuBoard();
      expect(board.place(7, 7, GomokuBoard.black), isTrue);
      expect(board.place(7, 7, GomokuBoard.white), isFalse);
      expect(board.place(-1, 7, GomokuBoard.white), isFalse);
      expect(board.place(7, 15, GomokuBoard.white), isFalse);
      expect(board.cells[7][7], GomokuBoard.black);
    });

    test('undo 撤销最后一手并清掉胜负；reset 清空', () {
      final board = GomokuBoard();
      for (var i = 0; i < 5; i++) {
        board.place(i, 0, GomokuBoard.black);
      }
      expect(board.winner, GomokuBoard.black);
      board.undo();
      expect(board.winner, GomokuBoard.empty);
      expect(board.history.length, 4);
      expect(board.cells[0][4], GomokuBoard.empty);
      board.reset();
      expect(board.history, isEmpty);
      expect(board.cells[0][0], GomokuBoard.empty);
    });

    test('fromMoves 按落子顺序重建棋盘', () {
      final moves = <GomokuMove>[
        const GomokuMove(7, 7, GomokuBoard.black),
        const GomokuMove(8, 8, GomokuBoard.white),
        const GomokuMove(6, 7, GomokuBoard.black),
      ];
      final board = GomokuBoard.fromMoves(15, moves);
      expect(board.cells[7][7], GomokuBoard.black);
      expect(board.cells[8][8], GomokuBoard.white);
      expect(board.cells[7][6], GomokuBoard.black);
      expect(board.history.length, 3);
    });
  });

  group('GomokuAi', () {
    test('空盘先占天元', () {
      final move = GomokuAi.choose(GomokuBoard(), GomokuBoard.black);
      expect(move, isNotNull);
      expect(move!.x, 7);
      expect(move.y, 7);
    });

    test('能五连时直接取胜', () {
      final board = GomokuBoard();
      for (var i = 0; i < 4; i++) {
        board.place(4 + i, 5, GomokuBoard.black);
      }
      final move = GomokuAi.choose(board, GomokuBoard.black);
      expect(move, isNotNull);
      expect(move!.seat, GomokuBoard.black);
      expect(board.isWinningMove(move.x, move.y, GomokuBoard.black), isTrue);
    });

    test('对手四连时必须堵', () {
      final board = GomokuBoard();
      for (var i = 0; i < 4; i++) {
        board.place(4 + i, 9, GomokuBoard.white);
      }
      final move = GomokuAi.choose(board, GomokuBoard.black);
      expect(move, isNotNull);
      // 两端任一即可，落上去必须能挡住白棋的五连点。
      final blocksEnd = (move!.x == 3 || move.x == 8) && move.y == 9;
      expect(blocksEnd, isTrue);
    });

    test('识别两个方向的断四威胁', () {
      final board = GomokuBoard();
      for (final (x, y) in [(4, 7), (5, 7), (8, 7), (7, 4), (7, 5), (7, 8)]) {
        board.place(x, y, GomokuBoard.black);
      }
      final defense = GomokuAi.choose(board, GomokuBoard.white);
      expect((defense?.x, defense?.y), (7, 7));
      expect(board.history, hasLength(6));
    });

    test('满盘时返回 null，不越界不崩溃', () {
      final board = GomokuBoard();
      for (var y = 0; y < 15; y++) {
        for (var x = 0; x < 15; x++) {
          if (board.winner != GomokuBoard.empty) break;
          board.place(
              x, y, (x + y).isEven ? GomokuBoard.black : GomokuBoard.white);
        }
        if (board.winner != GomokuBoard.empty) break;
      }
      // 人为填满剩余格（有胜负也算满盘）后调用不应抛异常。
      for (var y = 0; y < 15; y++) {
        for (var x = 0; x < 15; x++) {
          if (board.cells[y][x] == GomokuBoard.empty) {
            board.place(x, y, GomokuBoard.black);
          }
        }
      }
      expect(() => GomokuAi.choose(board, GomokuBoard.white), returnsNormally);
    });
  });

  testWidgets('棋盘可点击并回调落点；禁用时不回调', (tester) async {
    final board = GomokuBoard();
    board.place(7, 7, GomokuBoard.black);
    int? tappedX;
    int? tappedY;

    Widget build({required bool enabled}) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 300,
                child: GomokuBoardView(
                  board: board,
                  enabled: enabled,
                  onTap: (x, y) {
                    tappedX = x;
                    tappedY = y;
                  },
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(build(enabled: false));
    await tester.tap(find.byType(GomokuBoardView));
    expect(tappedX, isNull);

    await tester.pumpWidget(build(enabled: true));
    await tester.tap(find.byType(GomokuBoardView));
    expect(tappedX, isNotNull);
    expect(tappedY, isNotNull);
    expect(tappedX, inInclusiveRange(0, 14));
    expect(tappedY, inInclusiveRange(0, 14));
  });
}
