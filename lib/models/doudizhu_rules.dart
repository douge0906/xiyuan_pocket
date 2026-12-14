enum DoudizhuKind {
  single('单张'),
  pair('对子'),
  triple('三张'),
  tripleSingle('三带一'),
  triplePair('三带二'),
  straight('顺子'),
  pairs('连对'),
  triples('飞机'),
  planeSingles('飞机带单'),
  planePairs('飞机带对'),
  fourSingles('四带二'),
  fourPairs('四带两对'),
  bomb('炸弹'),
  rocket('王炸');

  const DoudizhuKind(this.label);
  final String label;
}

typedef DoudizhuPattern = ({DoudizhuKind kind, int rank, int size});

/// Card IDs 0–51 encode rank (3 through 2), then suit. 52/53 are the jokers.
abstract final class DoudizhuRules {
  static const deckSize = 54;
  static const ranks = [
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '10',
    'J',
    'Q',
    'K',
    'A',
    '2',
    '小王',
    '大王',
  ];
  static const suits = ['♠', '♥', '♣', '♦'];
  static const _ace = 11;

  static int rankOf(int id) => id < 52 ? id ~/ 4 : id - 39;

  static DoudizhuPattern? classify(List<int> cards) {
    final size = cards.length;
    if (size == 0 ||
        size > 20 ||
        cards.toSet().length != size ||
        cards.any((id) => id < 0 || id >= deckSize)) {
      return null;
    }

    final counts = List<int>.filled(ranks.length, 0);
    for (final id in cards) {
      counts[rankOf(id)]++;
    }
    final used = [
      for (var i = 0; i < counts.length; i++)
        if (counts[i] > 0) i
    ];
    final high = used.last;
    DoudizhuPattern match(DoudizhuKind kind, int rank) =>
        (kind: kind, rank: rank, size: size);

    if (used.length == 1) {
      return match(
          switch (size) {
            1 => DoudizhuKind.single,
            2 => DoudizhuKind.pair,
            3 => DoudizhuKind.triple,
            _ => DoudizhuKind.bomb,
          },
          high);
    }
    final bothJokers = counts[13] == 1 && counts[14] == 1;
    if (size == 2 && bothJokers) return match(DoudizhuKind.rocket, high);
    if (used.length == 2 && (size == 4 || size == 5)) {
      final triple = counts.indexOf(3);
      if (triple != -1) {
        return match(
            size == 4 ? DoudizhuKind.tripleSingle : DoudizhuKind.triplePair,
            triple);
      }
    }
    if (high <= _ace && high - used.first == used.length - 1) {
      if (size >= 5 && used.every((rank) => counts[rank] == 1)) {
        return match(DoudizhuKind.straight, high);
      }
      if (used.length >= 3 && used.every((rank) => counts[rank] == 2)) {
        return match(DoudizhuKind.pairs, high);
      }
      if (used.every((rank) => counts[rank] == 3)) {
        return match(DoudizhuKind.triples, high);
      }
    }

    if (size == 6 || size == 8) {
      for (final quad in used.where((rank) => counts[rank] == 4)) {
        final extra = used.where((rank) => rank != quad);
        if (size == 6 && !bothJokers) {
          return match(DoudizhuKind.fourSingles, quad);
        }
        if (size == 8 &&
            extra.length == 2 &&
            extra.every((rank) => counts[rank] == 2)) {
          return match(DoudizhuKind.fourPairs, quad);
        }
      }
    }
    for (final (stride, kind) in const [
      (4, DoudizhuKind.planeSingles),
      (5, DoudizhuKind.planePairs),
    ]) {
      final width = size ~/ stride;
      if (width < 2 || size % stride != 0) continue;
      for (var top = _ace; top >= width - 1; top--) {
        final start = top - width + 1;
        final body = counts.getRange(start, top + 1);
        if (body.any((count) => count != 3)) continue;
        final wings = used.where((rank) => rank < start || rank > top);
        final valid = stride == 4
            ? !bothJokers && wings.every((rank) => counts[rank] <= 2)
            : wings.length == width && wings.every((rank) => counts[rank] == 2);
        if (valid) return match(kind, top);
      }
    }
    return null;
  }

  static bool beats(DoudizhuPattern move, DoudizhuPattern incumbent) {
    if (incumbent.kind == DoudizhuKind.rocket) return false;
    if (move.kind == DoudizhuKind.rocket) return true;
    if (move.kind == DoudizhuKind.bomb && incumbent.kind != DoudizhuKind.bomb) {
      return true;
    }
    return move.kind == incumbent.kind &&
        move.size == incumbent.size &&
        move.rank > incumbent.rank;
  }
}
