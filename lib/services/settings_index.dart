/// 搜索结果与可点击入口共用标题。未在当前平台注册的动作不会被别名搜出。
abstract final class SettingsIndex {
  static String normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[\s·与/、\-，]'), '');
  static List<String> find(String query, Iterable<String> destinations,
      Map<String, String> aliases) {
    final terms = query
        .split(RegExp(r'[\s、,，]+'))
        .map(normalize)
        .where((v) => v.isNotEmpty)
        .toList();
    if (terms.isEmpty) return [];
    final q = normalize(query);
    final rows = <(String, int, int)>[];
    for (final (i, title) in destinations.indexed) {
      final name = normalize(title), extra = normalize(aliases[title] ?? '');
      if (!terms.every((term) => name.contains(term) || extra.contains(term))) {
        continue;
      }
      final rank = name == q
          ? 0
          : name.startsWith(q)
              ? 1
              : name.contains(q)
                  ? 2
                  : terms.every(name.contains)
                      ? 3
                      : 4;
      rows.add((title, rank, i));
    }
    rows.sort(
        (a, b) => a.$2 == b.$2 ? a.$3.compareTo(b.$3) : a.$2.compareTo(b.$2));
    return [for (final r in rows) r.$1];
  }
}
