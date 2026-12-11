import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/doudizhu_room.dart';
import 'package:xiyuan_pocket/models/doudizhu_rules.dart';

List<int> _cards(List<int> ranks) {
  final counts = <int, int>{};
  return [
    for (final rank in ranks)
      if (rank == 13 || rank == 14)
        rank + 39
      else
        rank * 4 +
            counts.update(rank, (copies) => copies + 1, ifAbsent: () => 0),
  ];
}

Matcher _error(String code) =>
    throwsA(isA<DoudizhuRoomError>().having((e) => e.code, 'code', code));

class _Table {
  _Table({Random? random, DateTime Function()? now})
      : room = DoudizhuRoom('甲', shuffle: random ?? Random(12), now: now) {
    tokens.add(room.hostToken);
    tokens.add(room.join('乙')['token'] as String);
    tokens.add(room.join('丙')['token'] as String);
  }

  final DoudizhuRoom room;
  final tokens = <String>[];

  Map<String, dynamic> state(int seat) => room.call(tokens[seat], 'state');

  Map<String, dynamic> act(int seat, String action,
      {int? bid, List<int>? cards}) {
    return room.call(
      tokens[seat],
      action,
      version: state(seat)['version'] as int,
      bid: bid,
      cards: cards,
    );
  }

  Map<String, dynamic> start() {
    act(1, 'ready');
    act(2, 'ready');
    return act(0, 'start');
  }
}

void main() {
  test('54 张、14 种牌型以及最大点数有确定解释', () {
    final cases = <DoudizhuKind, List<int>>{
      DoudizhuKind.single: [14],
      DoudizhuKind.pair: [12, 12],
      DoudizhuKind.triple: [12, 12, 12],
      DoudizhuKind.tripleSingle: [0, 0, 0, 13],
      DoudizhuKind.triplePair: [1, 1, 1, 12, 12],
      DoudizhuKind.straight: [7, 8, 9, 10, 11],
      DoudizhuKind.pairs: [9, 9, 10, 10, 11, 11],
      DoudizhuKind.triples: [10, 10, 10, 11, 11, 11],
      DoudizhuKind.planeSingles: [0, 0, 0, 1, 1, 1, 2, 2],
      DoudizhuKind.planePairs: [0, 0, 0, 1, 1, 1, 2, 2, 12, 12],
      DoudizhuKind.fourSingles: [2, 2, 2, 2, 12, 12],
      DoudizhuKind.fourPairs: [2, 2, 2, 2, 3, 3, 4, 4],
      DoudizhuKind.bomb: [12, 12, 12, 12],
      DoudizhuKind.rocket: [13, 14],
    };
    expect(cases.keys, containsAll(DoudizhuKind.values));
    for (final entry in cases.entries) {
      expect(DoudizhuRules.classify(_cards(entry.value))?.kind, entry.key);
    }
    expect(DoudizhuRules.deckSize, 54);
    expect(
        DoudizhuRules.classify(_cards(cases[DoudizhuKind.planePairs]!))?.rank,
        1);
  });

  test('无效组合、禁止进连牌的 2、双王翅膀和重复卡被拒绝', () {
    for (final ranks in [
      [8, 9, 10, 11, 12],
      [10, 10, 11, 11, 12, 12],
      [11, 11, 11, 12, 12, 12],
      [0, 0, 0, 0, 13, 14],
      [0, 0, 0, 1, 1, 1, 13, 14],
      [0, 0, 0, 0, 1, 1, 1, 1],
      [0, 0, 0, 0, 1, 1, 1, 3],
    ]) {
      expect(DoudizhuRules.classify(_cards(ranks)), isNull, reason: '$ranks');
    }
    expect(DoudizhuRules.classify([0, 0]), isNull);
    expect(DoudizhuRules.classify([54]), isNull);
    expect(DoudizhuRules.classify([-1]), isNull);
  });

  test('压牌要求同型同长度，飞机比较主牌，王炸与炸弹优先', () {
    DoudizhuPattern pattern(List<int> ranks) =>
        DoudizhuRules.classify(_cards(ranks))!;
    final low = pattern([0, 1, 2, 3, 4]);
    expect(DoudizhuRules.beats(pattern([1, 2, 3, 4, 5]), low), isTrue);
    expect(DoudizhuRules.beats(pattern([1, 2, 3, 4, 5, 6]), low), isFalse);
    expect(DoudizhuRules.beats(pattern([9]), low), isFalse);
    final bomb = pattern([0, 0, 0, 0]);
    final rocket = pattern([13, 14]);
    expect(DoudizhuRules.beats(bomb, low), isTrue);
    expect(DoudizhuRules.beats(rocket, bomb), isTrue);
    expect(DoudizhuRules.beats(bomb, rocket), isFalse);
    final plane = pattern([0, 0, 0, 1, 1, 1, 12, 12, 11, 11]);
    expect(DoudizhuRules.beats(pattern([1, 1, 1, 2, 2, 2, 0, 0, 3, 3]), plane),
        isTrue);
    expect(DoudizhuRules.beats(pattern([12, 12, 12, 12, 0, 1]), bomb), isFalse);
  });

  test('叫分按轮次递增，三家不叫重发，叫 3 分立即揭底牌', () {
    final table = _Table();
    expect(() => table.act(0, 'start'), _error('not_ready'));
    var state = table.start();
    final first = state['turn'] as int;
    expect(() => table.act((first + 1) % 3, 'bid', bid: 3), _error('turn'));
    final deal = state['deal'] as int;
    expect(state['bottom'], isEmpty);
    for (var i = 0; i < 3; i++) {
      state = table.act(state['turn'] as int, 'bid', bid: 0);
    }
    expect(state['deal'], deal + 1);
    expect(state['reason'], 'redeal');
    final starter = state['turn'] as int;
    final second = (starter + 1) % 3;
    table.act(starter, 'bid', bid: 1);
    expect(() => table.act(second, 'bid', bid: 1), _error('bid'));
    table.act(second, 'bid', bid: 3);
    final landlord = table.state(second);
    expect(landlord['landlord'], second);
    expect(landlord['turn'], second);
    expect(landlord['bottom'], hasLength(3));
    expect(landlord['hand'], hasLength(20));
  });

  test('断线先暂停再恢复同一手，超时结束且可以补位重开', () {
    var time = DateTime(2026);
    final table = _Table(now: () => time);
    final started = table.start();
    final hand = table.state(1)['hand'];
    time = time.add(const Duration(seconds: 8));
    table.state(2);
    expect(table.state(0)['pause'], isNotNull);
    expect(() => table.act(0, 'bid', bid: 1), _error('paused'));
    final rejoined = table.state(1);
    expect(rejoined['pause'], isNull);
    expect(rejoined['hand'], hand);
    expect(rejoined['turn'], started['turn']);

    for (var i = 0; i < 11; i++) {
      time = time.add(const Duration(seconds: 6));
      table.state(2);
    }
    expect(table.state(0)['phase'], 'aborted');
    expect(table.state(0)['reason'], 'disconnect');
    expect(table.state(0)['scores'], isNull);
    expect(() => table.state(1), _error('seat_expired'));
    expect(table.act(0, 'again')['phase'], 'lobby');
    expect(table.room.join('丁')['token'], isA<String>());
  });

  test('农民队获胜时地主只出过一手触发反春与零和结算', () {
    final table = _Table();
    final landlord = table.start()['turn'] as int;
    table.act(landlord, 'bid', bid: 3);
    final lead = (table.state(landlord)['hand'] as List<int>).first;
    table.act(landlord, 'play', cards: [lead]);
    final farmer = (landlord + 1) % 3;
    final reply = (table.state(farmer)['hand'] as List<int>).firstWhere(
        (id) => DoudizhuRules.rankOf(id) > DoudizhuRules.rankOf(lead));
    table.act(farmer, 'play', cards: [reply]);
    while (table.room.phase == DoudizhuPhase.playing) {
      table.act((farmer + 1) % 3, 'pass');
      table.act((farmer + 2) % 3, 'pass');
      final next = (table.state(farmer)['hand'] as List<int>).first;
      table.act(farmer, 'play', cards: [next]);
    }
    final result = table.state(landlord);
    expect(result['winner'], farmer);
    expect(result['spring'], 'reverse_spring');
    expect(result['multiplier'], 2);
    expect((result['scores'] as List<int>)[landlord], -12);
    expect((result['scores'] as List<int>).reduce((a, b) => a + b), 0);
  });
}
