import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/doudizhu_bot.dart';
import 'package:xiyuan_pocket/models/doudizhu_room.dart';
import 'package:xiyuan_pocket/models/doudizhu_rules.dart';
import 'package:xiyuan_pocket/services/doudizhu_local.dart';

List<int> _cards(List<int> ranks) {
  final suits = <int, int>{};
  return [
    for (final rank in ranks)
      if (rank >= 13)
        rank + 39
      else
        rank * 4 + suits.update(rank, (suit) => suit + 1, ifAbsent: () => 0),
  ];
}

DoudizhuState _turn(List<int> hand, List<int> trick,
        {int landlord = 0, int leader = 1, int opponentCards = 8}) =>
    DoudizhuState.fromJson({
      'version': 1,
      'phase': 'playing',
      'you': 0,
      'turn': 0,
      'leader': leader,
      'landlord': landlord,
      'deal': 1,
      'bid': 1,
      'multiplier': 1,
      'hand': hand,
      'trick': trick,
      'bottom': [],
      'players': [
        for (var seat = 0; seat < 3; seat++)
          {
            'name': '$seat',
            'ready': true,
            'online': true,
            'remaining': seat == 0 ? hand.length : opponentCards,
          },
      ],
    });

void main() {
  test('跟牌提示只含手牌，全部可出且优先保留炸弹', () {
    final hand = _cards([2, 2, 4, 4, 4, 4, 8, 8]);
    final trick = _cards([0, 0]);
    final hints = DoudizhuBot.suggestions(_turn(hand, trick));
    expect(hints.length, greaterThan(1));
    expect(hints.first, _cards([2, 2]));
    final previous = DoudizhuRules.classify(trick)!;
    for (final hint in hints) {
      expect(hand.toSet().containsAll(hint), isTrue);
      expect(
          DoudizhuRules.beats(DoudizhuRules.classify(hint)!, previous), isTrue);
    }
    expect(DoudizhuBot.suggestions(_turn(_cards([0, 0]), trick)), isEmpty);
  });

  test('能一次走完优先，农民会让队友报单，对手报单时压高牌', () {
    final teamTrick = _cards([1]);
    final finish = _cards([3]);
    expect(DoudizhuBot.play(_turn(finish, teamTrick, landlord: 2)), finish);
    expect(DoudizhuBot.play(_turn(_cards([3, 5]), teamTrick, landlord: 2)),
        isEmpty);
    expect(DoudizhuBot.play(_turn(_cards([3, 5]), teamTrick, opponentCards: 1)),
        _cards([5]));
  });

  test('跟牌识别飞机单翅、对翅、四带二和四带两对', () {
    final examples = [
      (
        [1, 1, 1, 2, 2, 2, 7, 8, 14],
        [0, 0, 0, 1, 1, 1, 7, 8],
        DoudizhuKind.planeSingles,
      ),
      (
        [1, 1, 1, 2, 2, 2, 7, 7, 8, 8, 14],
        [0, 0, 0, 1, 1, 1, 7, 7, 8, 8],
        DoudizhuKind.planePairs,
      ),
      (
        [4, 4, 4, 4, 5, 6, 14],
        [0, 0, 0, 0, 5, 6],
        DoudizhuKind.fourSingles,
      ),
      (
        [4, 4, 4, 4, 5, 5, 6, 6, 14],
        [0, 0, 0, 0, 5, 5, 6, 6],
        DoudizhuKind.fourPairs,
      ),
    ];
    for (final (hand, trick, kind) in examples) {
      final previous = _cards(trick);
      final chosen = DoudizhuBot.play(_turn(_cards(hand), previous));
      final shape = DoudizhuRules.classify(chosen)!;
      expect(shape.kind, kind);
      expect(DoudizhuRules.beats(shape, DoudizhuRules.classify(previous)!),
          isTrue);
    }
  });

  test('300 局走完整叫分、对局、结算和重开，离开后不能再推进', () async {
    for (var seed = 0; seed < 300; seed++) {
      final peer =
          DoudizhuLocalPeer('玩家', ('电脑 1', '电脑 2'), random: Random(seed));
      final waiting = peer.initial;
      expect(waiting.phase, DoudizhuPhase.lobby);
      expect(waiting.hand, isEmpty);
      expect((await peer.send('state')).version, waiting.version);
      var state = await peer.send('start', version: waiting.version);
      expect(state.hand, hasLength(17));
      expect(state.phase, DoudizhuPhase.bidding);
      for (var steps = 0; state.phase != DoudizhuPhase.finished; steps++) {
        expect(steps, lessThan(200), reason: '第 $seed 局未结束');
        final previousVersion = state.version;
        if (!state.myTurn) {
          state = await peer.send('state');
        } else if (state.phase == DoudizhuPhase.bidding) {
          state = await peer.send('bid',
              version: state.version, bid: DoudizhuBot.bid(state));
        } else {
          final play = DoudizhuBot.play(state);
          state = await peer.send(play.isEmpty ? 'pass' : 'play',
              version: state.version, cards: play);
        }
        expect(state.version, greaterThan(previousVersion));
        expect(state.pauseSeconds, isNull);
        expect(state.hand.length, state.players.first!.remaining);
      }
      expect(state.scores!.reduce((a, b) => a + b), 0);
      final next = await peer.send('again', version: state.version);
      expect(next.phase, DoudizhuPhase.bidding);
      expect(next.deal, state.deal + 1);
      expect(next.hand, hasLength(17));
      expect(next.trick, isEmpty);
      await peer.leave();
      await expectLater(peer.send('state'), throwsA(isA<DoudizhuRoomError>()));
    }
  });
}
