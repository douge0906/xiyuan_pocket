/// 五子棋棋盘模型：单人（AI）与联机共用。
///
/// 坐标约定与服务端一致：`x` 是列、`y` 是行，都从 0 开始；
/// `seat` 1 = 黑（先手），2 = 白。
class GomokuMove {
  const GomokuMove(this.x, this.y, this.seat);

  final int x;
  final int y;
  final int seat;
}

class GomokuBoard {
  GomokuBoard({this.size = 15})
      : cells = List.generate(size, (_) => List<int>.filled(size, empty));

  GomokuBoard.fromMoves(this.size, Iterable<GomokuMove> moves)
      : cells = List.generate(size, (_) => List<int>.filled(size, empty)) {
    for (final move in moves) {
      place(move.x, move.y, move.seat);
    }
  }

  static const int empty = 0;
  static const int black = 1;
  static const int white = 2;

  /// [winner] 的平局值。
  static const int draw = 3;

  final int size;

  /// `cells[y][x]`：行优先，画棋盘时按 x 列、y 行取。
  final List<List<int>> cells;
  final List<GomokuMove> history = [];

  /// 0 = 未结束，1/2 = 黑/白胜，[draw] = 平局。
  int winner = 0;

  bool get finished => winner != 0;
  bool get isFull => history.length >= size * size;
  GomokuMove? get lastMove => history.isEmpty ? null : history.last;

  int at(int x, int y) => cells[y][x];

  bool inside(int x, int y) => x >= 0 && y >= 0 && x < size && y < size;

  /// 落子；非法（越界 / 占位 / 已终局）返回 false。
  bool place(int x, int y, int seat) {
    if (finished || !inside(x, y) || cells[y][x] != empty) return false;
    cells[y][x] = seat;
    history.add(GomokuMove(x, y, seat));
    if (_hasFive(x, y, seat)) {
      winner = seat;
    } else if (isFull) {
      winner = draw;
    }
    return true;
  }

  /// 假设 [seat] 下在 (x,y) 是否能连成五子（不改变棋盘）。
  bool isWinningMove(int x, int y, int seat) {
    if (!inside(x, y) || cells[y][x] != empty) return false;
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      var count = 1;
      for (final sign in const [1, -1]) {
        var nx = x + dx * sign;
        var ny = y + dy * sign;
        while (inside(nx, ny) && cells[ny][nx] == seat) {
          count++;
          nx += dx * sign;
          ny += dy * sign;
        }
      }
      if (count >= 5) return true;
    }
    return false;
  }

  /// 撤回最后一手（终局也可撤）。
  void undo() {
    if (history.isEmpty) return;
    final move = history.removeLast();
    cells[move.y][move.x] = empty;
    winner = 0;
  }

  void reset() {
    for (final row in cells) {
      row.fillRange(0, row.length, empty);
    }
    history.clear();
    winner = 0;
  }

  bool _hasFive(int x, int y, int seat) {
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      var count = 1;
      for (final sign in const [1, -1]) {
        var nx = x + dx * sign;
        var ny = y + dy * sign;
        while (inside(nx, ny) && cells[ny][nx] == seat) {
          count++;
          nx += dx * sign;
          ny += dy * sign;
        }
      }
      if (count >= 5) return true;
    }
    return false;
  }
}

/// 房间里的一个座位。
class GomokuPlayer {
  const GomokuPlayer({
    required this.nickname,
    required this.seat,
    required this.ready,
    required this.host,
    required this.online,
  });

  final String nickname;

  /// 1 = 黑（先手），2 = 白。
  final int seat;
  final bool ready;
  final bool host;
  final bool online;

  factory GomokuPlayer.fromJson(Map<String, dynamic> json) {
    return GomokuPlayer(
      nickname: json['nickname']?.toString() ?? '玩家',
      seat: (json['seat'] as num?)?.toInt() ?? 0,
      ready: json['ready'] == true,
      host: json['host'] == true,
      online: json['online'] == true,
    );
  }
}

/// 「我」在这个房间里的身份。
class GomokuMe {
  const GomokuMe({
    required this.seat,
    required this.ready,
    required this.host,
  });

  final int seat;
  final bool ready;
  final bool host;

  factory GomokuMe.fromJson(Map<String, dynamic> json) {
    return GomokuMe(
      seat: (json['seat'] as num?)?.toInt() ?? 0,
      ready: json['ready'] == true,
      host: json['host'] == true,
    );
  }
}

/// 大厅列表里的一行（`GET /rooms` 的精简房间信息）。
class GomokuLobbyRoom {
  const GomokuLobbyRoom({
    required this.code,
    required this.name,
    required this.host,
    required this.players,
    required this.capacity,
    required this.hasPassword,
    this.joined = false,
    this.status = 'waiting',
  });

  final String code;
  final String name;
  final String host;
  final int players;
  final int capacity;
  final bool joined;
  final String status;
  bool get full => players >= capacity;
  final bool hasPassword;

  factory GomokuLobbyRoom.fromJson(Map<String, dynamic> json) {
    return GomokuLobbyRoom(
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      host: json['host']?.toString() ?? '',
      players: (json['players'] as num?)?.toInt() ?? 0,
      capacity: (json['capacity'] as num?)?.toInt() ?? 2,
      joined: json['joined'] == true,
      status: json['status']?.toString() ?? 'waiting',
      hasPassword: json['hasPassword'] == true,
    );
  }
}

/// 服务端 `GET /rooms/{code}` 返回的房间快照。
class GomokuRoom {
  const GomokuRoom({
    required this.code,
    required this.name,
    required this.status,
    required this.boardSize,
    required this.turn,
    required this.winner,
    required this.version,
    required this.hasPassword,
    required this.players,
    required this.moves,
    this.me,
    this.official = false,
  });

  static const String waiting = 'waiting';
  static const String playing = 'playing';
  static const String finished = 'finished';

  final String code;
  final String name;
  final String status;
  final int boardSize;

  /// 当前轮到谁：1 黑，2 白。
  final int turn;

  /// 0 = 未结束，1/2 = 黑/白胜，3 = 平局。
  final int winner;
  final int version;
  final bool hasPassword;
  final List<GomokuPlayer> players;
  final List<GomokuMove> moves;
  final GomokuMe? me;
  final bool official;

  bool get isWaiting => status == waiting;
  bool get isPlaying => status == playing;
  bool get isFinished => status == finished;
  bool get isFull => players.length >= 2;

  GomokuPlayer? get hostPlayer {
    for (final player in players) {
      if (player.host) return player;
    }
    return null;
  }

  GomokuPlayer? get myPlayer {
    for (final player in players) {
      if (player.seat == me?.seat) return player;
    }
    return null;
  }

  GomokuBoard get board => GomokuBoard.fromMoves(boardSize, moves);

  factory GomokuRoom.fromJson(Map<String, dynamic> json) {
    final players = <GomokuPlayer>[
      for (final item in (json['players'] as List? ?? const []))
        if (item is Map) GomokuPlayer.fromJson(Map<String, dynamic>.from(item)),
    ];
    final moves = <GomokuMove>[
      for (final item in (json['moves'] as List? ?? const []))
        if (item is Map)
          GomokuMove(
            (item['x'] as num?)?.toInt() ?? 0,
            (item['y'] as num?)?.toInt() ?? 0,
            (item['seat'] as num?)?.toInt() ?? 1,
          ),
    ];
    final me = json['me'];
    return GomokuRoom(
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      status: json['status']?.toString() ?? waiting,
      boardSize: (json['boardSize'] as num?)?.toInt() ?? 15,
      turn: (json['turn'] as num?)?.toInt() ?? 1,
      winner: (json['winner'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      hasPassword: json['hasPassword'] == true,
      players: players,
      moves: moves,
      official: json['official'] == true,
      me: me is Map ? GomokuMe.fromJson(Map<String, dynamic>.from(me)) : null,
    );
  }
}
