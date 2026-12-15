import 'dart:math';

typedef JsonMap = Map<String, dynamic>;
List<JsonMap> maps(dynamic list) => (list as List).cast<JsonMap>();
String courseScore(int points) => (points / 100).toStringAsFixed(2);

/// The school includes the lower bound but only includes an upper bound of 100.
({int lower, int upper}) scoreBand(String value) {
  final bounds = value.split('-').map(int.parse).toList();
  if (bounds.length != 2 ||
      bounds.first < 0 ||
      bounds.last > 100 ||
      bounds.first >= bounds.last) {
    throw const FormatException('无法识别分档');
  }
  return (
    lower: bounds.first * 100,
    upper: bounds.last * 100 - (bounds.last == 100 ? 0 : 1)
  );
}

class ScorePlan {
  const ScorePlan(this.total, this.indices);
  final int total;
  final List<int> indices;

  /// Exact knapsack in hundredths. Among equally high totals prefer a
  /// balanced response to a single very low answer.
  static ScorePlan? best(List<List<int>> options, String band, Set<int> used,
      {int ceiling = 10000}) {
    if (options.isEmpty ||
        options.length > 60 ||
        options.any((row) =>
            row.isEmpty ||
            row.length > 12 ||
            row.any((n) => n < 0 || n > 10000))) {
      return null;
    }
    final range = scoreBand(band);
    final maxima = options.map((row) => row.reduce(max)).toList();
    final full = maxima.reduce((a, b) => a + b);
    if (full != 10000) return null;
    final limit = full - range.lower;
    var states = <int, ({int cost, List<int> path})>{0: (cost: 0, path: [])};
    for (var i = 0; i < options.length; i++) {
      final next = <int, ({int cost, List<int> path})>{};
      for (final state in states.entries) {
        for (var j = 0; j < options[i].length; j++) {
          final loss = maxima[i] - options[i][j];
          final sum = state.key + loss;
          if (sum > limit) continue;
          final cost = state.value.cost +
              pow((loss * 100 / max(1, maxima[i])).round(), 2).toInt();
          if (next[sum] == null || next[sum]!.cost > cost) {
            next[sum] = (cost: cost, path: [...state.value.path, j]);
          }
        }
      }
      states = next;
    }
    for (var total = min(range.upper, ceiling); total >= range.lower; total--) {
      final hit = states[full - total];
      if (hit != null && !used.contains(total)) {
        return ScorePlan(total, hit.path);
      }
    }
    return null;
  }
}

class RankPlan {
  RankPlan(JsonMap data)
      : bands = maps(data['bands']),
        groups = [
          for (final group in data['lists']) [...maps(group)]
        ],
        signature = data['sig'];
  final List<JsonMap> bands;
  final List<List<JsonMap>> groups;
  final String signature;
  int capacity(int i) => bands[i - 1]['max'];
  bool get ready =>
      groups.first.isEmpty &&
      List.generate(bands.length, (i) => i + 1)
          .every((i) => groups[i].length <= capacity(i));
  List<List<String>> get ids => [
        for (final group in groups.skip(1))
          [for (final item in group) item['key'] as String]
      ];

  bool changedFrom(RankPlan other) {
    if (groups.length != other.groups.length) return true;
    for (var i = 0; i < groups.length; i++) {
      final before = other.groups[i];
      final after = groups[i];
      if (before.length != after.length) return true;
      for (var j = 0; j < after.length; j++) {
        if (before[j]['key'] != after[j]['key']) return true;
      }
    }
    return false;
  }

  /// Keep completed evaluations in their original bands. Draft changes are
  /// isolated so an insufficient quota never leaves a half-applied order.
  bool assign() {
    final rest =
        groups.expand((g) => g).where((r) => r['done'] != true).toList();
    final result =
        groups.map((g) => g.where((r) => r['done'] == true).toList()).toList();
    if (result.first.isNotEmpty) return false;
    for (var i = 1; i < groups.length; i++) {
      if (result[i].length > capacity(i)) return false;
      while (result[i].length < capacity(i) && rest.isNotEmpty) {
        result[i].add(rest.removeAt(0));
      }
    }
    if (rest.isNotEmpty) return false;
    _remember();
    groups.setAll(0, result);
    return true;
  }

  // Keep each band's size, including any pending courses in their slots.
  void shuffleCompleted() {
    if (!ready || !allowRegrade) return;
    final completed =
        groups.expand((g) => g).where((r) => r['done'] == true).toList();
    if (completed.length < 2) return;
    final shuffled = [...completed]..shuffle();
    if (completed.indexed.every((e) => identical(e.$2, shuffled[e.$1]))) {
      shuffled.add(shuffled.removeAt(0));
    }
    _remember();
    var i = 0;
    for (final group in groups) {
      for (var j = 0; j < group.length; j++) {
        if (group[j]['done'] == true) group[j] = shuffled[i++];
      }
    }
  }

  bool allowRegrade = false;
  final _history = <List<List<JsonMap>>>[];
  bool get canUndo => _history.isNotEmpty;

  void _remember() {
    if (_history.length >= 32) _history.removeAt(0);
    _history.add([
      for (final group in groups) [...group]
    ]);
  }

  void undo() {
    if (canUndo) groups.setAll(0, _history.removeLast());
  }

  void lockRegrades() {
    allowRegrade = false;
    _history.clear();
  }

  List<JsonMap> get affected => [
        for (int i = 1; i < groups.length; i++)
          for (final r in groups[i])
            if (r['done'] == true && r['band'] != bands[i - 1]['range']) r
      ];

  bool move(int from, int index, int to, {int? at}) {
    if (from < 0 ||
        from >= groups.length ||
        to < 0 ||
        to >= groups.length ||
        index < 0 ||
        index >= groups[from].length ||
        (at != null && (at < 0 || at > groups[to].length))) {
      return false;
    }
    final item = groups[from][index];
    if (from == to) {
      if (at == null || at == index || at >= groups[to].length) return false;
      _remember();
      groups[to].insert(at, groups[from].removeAt(index));
      return true;
    }
    bool movable(JsonMap r) => r['done'] != true || allowRegrade;
    if (!movable(item) || to == 0) return false;
    if (groups[to].length >= capacity(to)) {
      final other = at ?? groups[to].lastIndexWhere(movable);
      if (other < 0 ||
          other >= groups[to].length ||
          !movable(groups[to][other])) {
        return false;
      }
      _remember();
      groups[from][index] = groups[to][other];
      groups[to][other] = item;
    } else {
      _remember();
      groups[from].removeAt(index);
      groups[to].insert(at ?? groups[to].length, item);
    }
    return true;
  }
}

class CourseOriginal {
  const CourseOriginal(this.ids, this.plan, this.comment);
  final List<Object> ids;
  final ScorePlan plan;
  final String comment;

  bool matches(ScorePlan other, String text) =>
      comment == text &&
      plan.total == other.total &&
      plan.indices.length == other.indices.length &&
      plan.indices.indexed.every((e) => other.indices[e.$1] == e.$2);
}

class CourseDraft {
  CourseDraft(this.row, this.form, this.plan, this.comment, {this.original});
  final JsonMap row, form;
  final CourseOriginal? original;
  final ScorePlan plan;
  String comment;

  bool get changed => original?.matches(plan, comment) != true;
  static List<List<int>> points(JsonMap form) => [
        for (final group in form['options'])
          [for (final o in maps(group)) o['points'] as int]
      ];

  static List<String> suggestions() {
    const first = [
      '课堂讲解条理清晰',
      '课程重点比较突出',
      '课堂内容安排紧凑',
      '老师讲解很有耐心',
      '老师备课充分',
      '课堂节奏把握得好',
      '课程内容循序渐进',
      '老师重视课堂互动'
    ];
    const last = [
      '希望继续多用实例帮助我们理解难点。',
      '希望今后能有更多课堂练习和讨论。',
      '希望课后能提供一些拓展学习资料。',
      '如果能增加阶段性回顾，复习时会更方便。',
      '希望继续保留课堂答疑的时间。'
    ];
    return [
      for (final a in first)
        for (final b in last) '$a，$b'
    ]..shuffle();
  }
}
