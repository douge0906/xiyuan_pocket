import 'dart:math';

import 'doudizhu_rules.dart';

enum DoudizhuPhase { lobby, bidding, playing, finished, aborted }

class DoudizhuRoomError implements Exception {
  const DoudizhuRoomError(this.code);
  final String code;
}

class _Player {
  _Player(this.nickname, this.token, this.lastSeen);

  final String nickname;
  final String token;
  DateTime lastSeen;
  bool ready = false;
  final hand = <int>[];
  int plays = 0;
  String? action;
}

/// The host is the only owner of the deck. Each reply is scoped to one seat.
class DoudizhuRoom {
  DoudizhuRoom(
    String nickname, {
    Random? shuffle,
    DateTime Function()? now,
    bool trackPresence = true,
  })  : _shuffle = shuffle ?? Random.secure(),
        _now = now ?? DateTime.now,
        _trackPresence = trackPresence {
    _players[0] = _newPlayer(nickname)..ready = true;
  }

  static const offlineAfter = Duration(seconds: 6);
  static const expiresAfter = Duration(seconds: 66);

  final Random _shuffle;
  final DateTime Function() _now;
  final bool _trackPresence;
  final _secure = Random.secure();
  final _players = List<_Player?>.filled(3, null);
  final _bottom = <int>[];
  final _trick = <int>[];
  DoudizhuPhase _phase = DoudizhuPhase.lobby;
  int _version = 0;
  int _deal = 0;
  int? _turn;
  int? _leader;
  int? _landlord;
  int? _winningSeat;
  int? _highBidder;
  int _highestBid = 0;
  int _bidCount = 0;
  int _passes = 0;
  int _multiplier = 1;
  String? _spring;
  String? _reason;
  List<int>? _scores;

  String get hostToken => _players.first!.token;
  DoudizhuPhase get phase => _phase;
  bool get _active =>
      _phase == DoudizhuPhase.bidding || _phase == DoudizhuPhase.playing;

  _Player _newPlayer(String nickname) {
    final name = nickname.trim();
    if (name.isEmpty ||
        name.runes.length > 12 ||
        name.runes.any((c) => c < 32 || c == 127)) {
      throw const DoudizhuRoomError('nickname');
    }
    final token = List.generate(
      4,
      (_) => _secure.nextInt(1 << 30).toRadixString(16).padLeft(8, '0'),
    ).join();
    return _Player(name, token, _now());
  }

  Map<String, dynamic> join(String nickname) {
    _maintain();
    if (_phase != DoudizhuPhase.lobby) {
      throw const DoudizhuRoomError('already_started');
    }
    final seat = _players.indexOf(null);
    if (seat == -1) throw const DoudizhuRoomError('full');
    final player = _players[seat] = _newPlayer(nickname);
    _version++;
    return {'token': player.token, 'room': _snapshot(seat)};
  }

  Map<String, dynamic> call(
    String token,
    String action, {
    int? version,
    int? bid,
    List<int>? cards,
  }) {
    _maintain();
    final seat = _players.indexWhere((p) => p?.token == token);
    if (seat < 0) throw const DoudizhuRoomError('seat_expired');
    final player = _players[seat]!..lastSeen = _now();
    if (action == 'state') return _snapshot(seat);
    if (action == 'leave') {
      if (seat == 0) throw const DoudizhuRoomError('host_controls_room');
      if (_active) _abort('left');
      _players[seat] = null;
      _version++;
      return {'left': true};
    }
    if (version != _version) throw const DoudizhuRoomError('stale');
    if (_active && _pausedPlayers().isNotEmpty) {
      throw const DoudizhuRoomError('paused');
    }
    switch (action) {
      case 'ready':
        if (_phase != DoudizhuPhase.lobby || seat == 0) {
          throw const DoudizhuRoomError('stage');
        }
        player.ready = !player.ready;
      case 'start':
        if (_phase != DoudizhuPhase.lobby ||
            seat != 0 ||
            _players.any((p) => p == null || !p.ready || _offline(p))) {
          throw const DoudizhuRoomError('not_ready');
        }
        _dealCards(_shuffle.nextInt(3));
      case 'bid':
        _checkTurn(seat, DoudizhuPhase.bidding);
        if (bid == null ||
            bid < 0 ||
            bid > 3 ||
            (bid != 0 && bid <= _highestBid)) {
          throw const DoudizhuRoomError('bid');
        }
        _bid(seat, bid);
      case 'play':
        _checkTurn(seat, DoudizhuPhase.playing);
        _play(seat, cards ?? const []);
      case 'pass':
        _checkTurn(seat, DoudizhuPhase.playing);
        if (_trick.isEmpty) throw const DoudizhuRoomError('must_lead');
        _pass(seat);
      case 'again':
        if (seat != 0 ||
            (_phase != DoudizhuPhase.finished &&
                _phase != DoudizhuPhase.aborted)) {
          throw const DoudizhuRoomError('stage');
        }
        _returnToLobby();
      default:
        throw const DoudizhuRoomError('unsupported');
    }
    _version++;
    return _snapshot(seat);
  }

  void _checkTurn(int seat, DoudizhuPhase phase) {
    if (_phase != phase) throw const DoudizhuRoomError('stage');
    if (_turn != seat) throw const DoudizhuRoomError('turn');
  }

  bool _offline(_Player player) =>
      _trackPresence && _now().difference(player.lastSeen) >= offlineAfter;
  bool _expired(_Player player) =>
      _trackPresence && _now().difference(player.lastSeen) >= expiresAfter;

  List<int> _pausedPlayers() => [
        for (var seat = 1; seat < _players.length; seat++)
          if (_players[seat] case final player? when _offline(player)) seat,
      ];

  void _maintain() {
    var changed = false;
    for (var seat = 1; seat < _players.length; seat++) {
      final player = _players[seat];
      if (player == null || !_expired(player)) continue;
      if (_active) _abort('disconnect');
      _players[seat] = null;
      changed = true;
    }
    if (changed) _version++;
  }

  void _abort(String reason) {
    _phase = DoudizhuPhase.aborted;
    _turn = null;
    _reason = reason;
  }

  void _clearRound() {
    _turn = null;
    _leader = null;
    _landlord = null;
    _winningSeat = null;
    _highBidder = null;
    _highestBid = 0;
    _bidCount = 0;
    _passes = 0;
    _multiplier = 1;
    _spring = null;
    _scores = null;
    _reason = null;
    _trick.clear();
    _bottom.clear();
    for (final player in _players.whereType<_Player>()) {
      player.hand.clear();
      player.plays = 0;
      player.action = null;
    }
  }

  void _returnToLobby() {
    _clearRound();
    _phase = DoudizhuPhase.lobby;
    for (var i = 0; i < _players.length; i++) {
      _players[i]?.ready = i == 0;
    }
  }

  void _dealCards(int first) {
    _clearRound();
    final deck = List.generate(DoudizhuRules.deckSize, (id) => id)
      ..shuffle(_shuffle);
    for (var seat = 0; seat < 3; seat++) {
      _players[seat]!
          .hand
          .addAll(deck.sublist(seat * 17, seat * 17 + 17)..sort());
    }
    _bottom.addAll(deck.skip(51));
    _turn = first;
    _phase = DoudizhuPhase.bidding;
    _deal++;
  }

  void _bid(int seat, int value) {
    _players[seat]!.action = value == 0 ? 'no_bid' : 'bid_$value';
    _bidCount++;
    if (value > _highestBid) {
      _highestBid = value;
      _highBidder = seat;
    }
    if (value < 3 && _bidCount < 3) {
      _turn = (seat + 1) % 3;
      return;
    }
    final landlord = _highBidder;
    if (landlord == null) {
      _dealCards((seat + 2) % 3);
      _reason = 'redeal';
      return;
    }
    _phase = DoudizhuPhase.playing;
    _landlord = landlord;
    _turn = landlord;
    _reason = null;
    for (final player in _players.whereType<_Player>()) {
      player.action = null;
    }
    _players[landlord]!.hand
      ..addAll(_bottom)
      ..sort();
  }

  void _play(int seat, List<int> cards) {
    final player = _players[seat]!;
    final pattern = DoudizhuRules.classify(cards);
    if (pattern == null) throw const DoudizhuRoomError('pattern');
    if (!cards.every(player.hand.contains)) {
      throw const DoudizhuRoomError('not_owned');
    }
    if (_trick.isNotEmpty &&
        !DoudizhuRules.beats(pattern, DoudizhuRules.classify(_trick)!)) {
      throw const DoudizhuRoomError('too_small');
    }
    final sent = cards.toSet();
    player.hand.removeWhere(sent.contains);
    player.plays++;
    for (final p in _players.whereType<_Player>()) {
      p.action = null;
    }
    _trick
      ..clear()
      ..addAll([...cards]..sort());
    _leader = seat;
    _passes = 0;
    if (pattern.kind == DoudizhuKind.bomb ||
        pattern.kind == DoudizhuKind.rocket) {
      _multiplier *= 2;
    }
    if (player.hand.isEmpty) {
      _settle(seat);
    } else {
      _turn = (seat + 1) % 3;
    }
  }

  void _pass(int seat) {
    _players[seat]!.action = 'pass';
    _passes++;
    _turn = (seat + 1) % 3;
    if (_passes == 2) {
      _turn = _leader;
      _trick.clear();
      _passes = 0;
      for (final player in _players.whereType<_Player>()) {
        player.action = null;
      }
    }
  }

  void _settle(int winner) {
    final landlordWon = winner == _landlord;
    if (landlordWon &&
        _players
            .asMap()
            .entries
            .every((e) => e.key == _landlord || e.value!.plays == 0)) {
      _spring = 'spring';
    } else if (!landlordWon && _players[_landlord!]!.plays == 1) {
      _spring = 'reverse_spring';
    }
    if (_spring != null) _multiplier *= 2;
    final base = _highestBid * _multiplier * (landlordWon ? 1 : -1);
    _scores = List.generate(3, (seat) => seat == _landlord ? 2 * base : -base);
    _winningSeat = winner;
    _phase = DoudizhuPhase.finished;
    _turn = null;
  }

  Map<String, dynamic> _snapshot(int seat) {
    final paused = _active ? _pausedPlayers() : <int>[];
    final elapsed =
        paused.map((i) => _now().difference(_players[i]!.lastSeen).inSeconds);
    final remaining =
        elapsed.isEmpty ? null : expiresAfter.inSeconds - elapsed.reduce(max);
    return {
      'version': _version,
      'phase': _phase.name,
      'you': seat,
      'deal': _deal,
      'turn': _turn,
      'landlord': _landlord,
      'leader': _leader,
      'winner': _winningSeat,
      'bid': _highestBid,
      'multiplier': _multiplier,
      'spring': _spring,
      'reason': _reason,
      'scores': _scores,
      'pause': remaining,
      'bottom': _landlord == null ? <int>[] : [..._bottom],
      'trick': [..._trick],
      'hand': [..._players[seat]!.hand],
      'players': [
        for (var i = 0; i < _players.length; i++)
          if (_players[i] case final p?)
            {
              'name': p.nickname,
              'ready': p.ready,
              'remaining': p.hand.length,
              'online': i == 0 || !_offline(p),
              'action': p.action,
            }
          else
            null,
      ],
    };
  }
}

typedef DoudizhuSeat = ({
  String name,
  bool ready,
  int remaining,
  bool online,
  String? action
});

class DoudizhuState {
  DoudizhuState.fromJson(Map<String, dynamic> data)
      : version = data['version'] as int,
        phase = DoudizhuPhase.values.byName(data['phase'] as String),
        you = data['you'] as int,
        deal = data['deal'] as int,
        turn = data['turn'] as int?,
        landlord = data['landlord'] as int?,
        leader = data['leader'] as int?,
        winner = data['winner'] as int?,
        bid = data['bid'] as int,
        multiplier = data['multiplier'] as int,
        spring = data['spring'] as String?,
        reason = data['reason'] as String?,
        pauseSeconds = data['pause'] as int?,
        hand = List<int>.from(data['hand'] as List),
        trick = List<int>.from(data['trick'] as List),
        bottom = List<int>.from(data['bottom'] as List),
        scores = data['scores'] == null
            ? null
            : List<int>.from(data['scores'] as List),
        players = [
          for (final player in data['players'] as List)
            if (player == null)
              null
            else
              (
                name: player['name'] as String,
                ready: player['ready'] as bool,
                remaining: player['remaining'] as int,
                online: player['online'] as bool,
                action: player['action'] as String?,
              ),
        ];

  final int version;
  final DoudizhuPhase phase;
  final int you;
  final int deal;
  final int? turn;
  final int? landlord;
  final int? leader;
  final int? winner;
  final int bid;
  final int multiplier;
  final String? spring;
  final String? reason;
  final int? pauseSeconds;
  final List<int> hand;
  final List<int> trick;
  final List<int> bottom;
  final List<int>? scores;
  final List<DoudizhuSeat?> players;

  bool get isHost => you == 0;
  bool get myTurn => you == turn && pauseSeconds == null;
}

abstract interface class DoudizhuPeer {
  Future<DoudizhuState> send(
    String action, {
    int? version,
    int? bid,
    List<int>? cards,
  });

  Future<void> leave();
  void close();
}
