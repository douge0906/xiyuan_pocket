import 'dart:math';

import 'doudizhu_room.dart';
import 'doudizhu_rules.dart';

typedef _Move = ({List<int> cards, DoudizhuPattern pattern});

/// A casual player using its own hand and the public table state.
abstract final class DoudizhuBot {
  static int bid(DoudizhuState state) {
    final ranks = _byRank(state.hand);
    var strength =
        ranks[12].length * 2 + ranks[13].length * 3 + ranks[14].length * 4;
    strength += ranks.where((cards) => cards.length == 4).length * 5;
    final wanted = switch (strength) {
      >= 12 => 3,
      >= 8 => 2,
      >= 5 => 1,
      _ => state.reason == 'redeal' ? 1 : 0,
    };
    return wanted > state.bid ? wanted : 0;
  }

  static List<int> play(DoudizhuState state) {
    final previous = DoudizhuRules.classify(state.trick);
    final wholeHand = DoudizhuRules.classify(state.hand);
    if (wholeHand != null &&
        (previous == null || DoudizhuRules.beats(wholeHand, previous))) {
      return state.hand;
    }

    final farmer = state.you != state.landlord;
    if (previous != null && farmer && state.leader != state.landlord) {
      return const []; // Let the other farmer keep the lead.
    }
    final nearestOpponent = [
      for (var seat = 0; seat < state.players.length; seat++)
        if (seat != state.you && (!farmer || seat == state.landlord))
          state.players[seat]!.remaining,
    ].reduce(min);
    final ranks = _byRank(state.hand);
    final leading = previous == null;

    List<int> best = const [];
    int? bestScore;
    for (final move in _moves(ranks, previous)) {
      final pattern = move.pattern;
      final explosive = pattern.kind == DoudizhuKind.bomb ||
          pattern.kind == DoudizhuKind.rocket;
      if (!leading &&
          explosive &&
          nearestOpponent > 4 &&
          state.hand.length - move.cards.length > 2) {
        continue;
      }
      final splitCost = _splitCost(ranks, move.cards);
      var score = splitCost * 5 + pattern.rank + (explosive ? 60 : 0);
      if (leading) score -= move.cards.length * 8;
      if (nearestOpponent == 1 && pattern.kind == DoudizhuKind.single) {
        // If we have to play a single against an opponent about to win, play high.
        score += (leading ? 70 : 0) - pattern.rank * 8;
      }
      if (bestScore == null || score < bestScore) {
        bestScore = score;
        best = move.cards;
      }
    }
    return best;
  }

  /// Valid suggestions from the player's own hand and the visible trick.
  static List<List<int>> suggestions(DoudizhuState state) {
    final previous = DoudizhuRules.classify(state.trick);
    final ranks = _byRank(state.hand);
    final moves = _moves(ranks, previous);
    int cost(_Move move) {
      final kind = move.pattern.kind;
      final penalty =
          kind == DoudizhuKind.bomb || kind == DoudizhuKind.rocket ? 80 : 0;
      return penalty +
          _splitCost(ranks, move.cards) * 5 +
          move.pattern.rank -
          (previous == null ? move.cards.length * 5 : 0);
    }

    moves.sort((a, b) => cost(a).compareTo(cost(b)));
    final seen = <String>{};
    final whole = DoudizhuRules.classify(state.hand);
    final canFinish = whole != null &&
        (previous == null || DoudizhuRules.beats(whole, previous));
    return [
      for (final cards in [
        if (canFinish) state.hand,
        ...moves.map((m) => m.cards)
      ])
        if (seen.add((cards.toList()..sort()).join(','))) cards,
    ];
  }

  static List<List<int>> _byRank(List<int> hand) {
    final ranks = List.generate(DoudizhuRules.ranks.length, (_) => <int>[]);
    for (final card in hand) {
      ranks[DoudizhuRules.rankOf(card)].add(card);
    }
    return ranks;
  }

  static int _splitCost(List<List<int>> ranks, List<int> cards) {
    final used = List<int>.filled(ranks.length, 0);
    for (final card in cards) {
      used[DoudizhuRules.rankOf(card)]++;
    }
    var cost = 0;
    var singleRun = 0;
    var pairRun = 0;
    var singlesBroken = false;
    var pairsBroken = false;
    for (var rank = 0; rank < ranks.length; rank++) {
      final count = ranks[rank].length;
      final taken = used[rank];
      if (taken > 0 && taken < count) cost += count == 4 ? 12 : 2;
      if (rank <= 11 && count >= 1) {
        singleRun++;
        singlesBroken |= taken == count;
      } else {
        if (singleRun >= 5 && singlesBroken) cost += 2;
        singleRun = 0;
        singlesBroken = false;
      }
      if (rank <= 11 && count >= 2) {
        pairRun++;
        pairsBroken |= count - taken < 2;
      } else {
        if (pairRun >= 3 && pairsBroken) cost += 2;
        pairRun = 0;
        pairsBroken = false;
      }
    }
    return cost;
  }

  static List<_Move> _moves(List<List<int>> ranks, DoudizhuPattern? previous) {
    final moves = <_Move>[];
    void add(List<int> cards) {
      final pattern = DoudizhuRules.classify(cards);
      if (pattern != null &&
          (previous == null || DoudizhuRules.beats(pattern, previous))) {
        moves.add((cards: cards, pattern: pattern));
      }
    }

    void attach(List<int> body, int low, int high, int count) {
      for (final size in [1, 2]) {
        final available = [
          for (var rank = 0; rank < ranks.length; rank++)
            if ((rank < low || rank > high) && ranks[rank].length >= size) rank,
        ]..sort((a, b) {
            // Prefer to leave jokers and high cards in hand when choosing wings.
            final costA = ranks[a].length + (a >= 12 ? 5 : 0);
            final costB = ranks[b].length + (b >= 12 ? 5 : 0);
            final byCost = costA.compareTo(costB);
            return byCost != 0 ? byCost : a.compareTo(b);
          });
        final wings = <int>[];
        for (final rank in available) {
          if (size == 1 && rank >= 13 && wings.any((card) => card >= 52)) {
            continue;
          }
          final limit = size == 1 ? min(2, count - wings.length) : size;
          wings.addAll(ranks[rank].take(limit));
          if (wings.length == count * size) {
            add([...body, ...wings]);
            break;
          }
        }
      }
    }

    for (var rank = 0; rank < ranks.length; rank++) {
      final group = ranks[rank];
      for (var size = 1; size <= group.length; size++) {
        final body = group.take(size).toList();
        add(body);
        if (size >= 3) attach(body, rank, rank, size == 3 ? 1 : 2);
      }
    }
    if (ranks[13].isNotEmpty && ranks[14].isNotEmpty) add([52, 53]);

    for (final (size, minimum) in const [(1, 5), (2, 3), (3, 2)]) {
      for (var low = 0; low <= 11 - minimum + 1; low++) {
        final body = <int>[];
        for (var high = low; high <= 11 && ranks[high].length >= size; high++) {
          body.addAll(ranks[high].take(size));
          final length = high - low + 1;
          if (length < minimum) continue;
          add(List.of(body));
          if (size == 3) attach(body, low, high, length);
        }
      }
    }
    return moves;
  }
}
