import 'dart:math';

import '../models/doudizhu_bot.dart';
import '../models/doudizhu_room.dart';

/// In-process room with two computer seats. Each refresh advances one turn.
class DoudizhuLocalPeer implements DoudizhuPeer {
  DoudizhuLocalPeer(String playerName, (String, String) botNames,
      {Random? random})
      : _room =
            DoudizhuRoom(playerName, shuffle: random, trackPresence: false) {
    _tokens = [
      _room.hostToken,
      _room.join(botNames.$1)['token'] as String,
      _room.join(botNames.$2)['token'] as String,
    ];
    initial = _start();
  }

  final DoudizhuRoom _room;
  late final List<String> _tokens;
  late final DoudizhuState initial;
  bool _closed = false;

  DoudizhuState _view(int seat) =>
      DoudizhuState.fromJson(_room.call(_tokens[seat], 'state'));

  DoudizhuState _start() {
    for (var seat = 1; seat < _tokens.length; seat++) {
      _room.call(_tokens[seat], 'ready', version: _view(seat).version);
    }
    return DoudizhuState.fromJson(
        _room.call(_tokens[0], 'start', version: _view(0).version));
  }

  @override
  Future<DoudizhuState> send(
    String action, {
    int? version,
    int? bid,
    List<int>? cards,
  }) async {
    if (_closed) throw const DoudizhuRoomError('seat_expired');
    if (action == 'state') {
      final next = _view(0);
      final turn = next.turn;
      if (turn == null || turn == next.you) return next;
      final bot = _view(turn);
      if (bot.phase == DoudizhuPhase.bidding) {
        _room.call(_tokens[turn], 'bid',
            version: bot.version, bid: DoudizhuBot.bid(bot));
      } else {
        final play = DoudizhuBot.play(bot);
        _room.call(_tokens[turn], play.isEmpty ? 'pass' : 'play',
            version: bot.version, cards: play);
      }
      return _view(0);
    }
    final response = _room.call(_tokens[0], action,
        version: version, bid: bid, cards: cards);
    return action == 'again' ? _start() : DoudizhuState.fromJson(response);
  }

  @override
  Future<void> leave() async => close();

  @override
  void close() => _closed = true;
}
