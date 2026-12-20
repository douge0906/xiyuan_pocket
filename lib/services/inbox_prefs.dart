import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/message.dart';
import 'storage_service.dart';
import 'brief_prefs.dart';

class InboxPrefs {
  static final revision = ValueNotifier(0);
  final SharedPreferences prefs;
  final String key;
  final BriefPrefs brief;

  int _cachedRev = -1;
  final Map<String, List<String>> _listCache = {};
  final Map<String, Set<String>> _setCache = {};
  final Map<String, List<Message>> _savedCache = {};
  final Map<String, Set<String>> _savedKeysCache = {};
  final Map<String, List<String>> _keywordsCache = {};
  Map<String, int>? _orderMapCache;

  InboxPrefs(this.prefs, this.key, this.brief);

  void _syncCache() {
    final rev = revision.value;
    if (_cachedRev == rev) return;
    _cachedRev = rev;
    _listCache.clear();
    _setCache.clear();
    _savedCache.clear();
    _savedKeysCache.clear();
    _keywordsCache.clear();
    _orderMapCache = null;
  }

  static Future<InboxPrefs> load() async {
    final p = await SharedPreferences.getInstance();
    return InboxPrefs(
        p, StorageService.scopedKey(p, 'inbox_v1'), await BriefPrefs.load());
  }

  bool get current => key == StorageService.scopedKey(prefs, 'inbox_v1');

  List<String> list(String k) {
    _syncCache();
    return _listCache.putIfAbsent(
        k, () => List<String>.unmodifiable(prefs.getStringList('${key}_$k') ?? const []));
  }

  Set<String> _set(String k) {
    _syncCache();
    return _setCache.putIfAbsent(k, () => list(k).toSet());
  }

  int number(String k, int fallback) => prefs.getInt('${key}_$k') ?? fallback;
  Future<void> put(String k, Object value) async {
    if (!current) return;
    if (value is int) {
      await prefs.setInt('${key}_$k', value);
    } else {
      await prefs.setStringList('${key}_$k', value as List<String>);
    }
    _cachedRev = -1;
    revision.value++;
  }

  bool has(String k, String id) => _set(k).contains(id);
  Future<void> flip(String k, String id) async {
    final v = list(k).toList();
    if (!v.remove(id)) v.add(id);
    await put(k, v);
  }

  List<Message> saved(String k) {
    _syncCache();
    final cached = _savedCache[k];
    if (cached != null) return List<Message>.of(cached);
    final items = <Message>[];
    for (final raw in list(k)) {
      try {
        items.add(Message.fromJson(jsonDecode(raw)));
      } catch (_) {
        continue;
      }
    }
    _savedCache[k] = items;
    _savedKeysCache[k] = items.map((m) => m.key).toSet();
    return List<Message>.of(items);
  }

  Set<String> savedKeys(String k) {
    _syncCache();
    final cached = _savedKeysCache[k];
    if (cached != null) return cached;
    saved(k);
    return _savedKeysCache[k] ?? const <String>{};
  }

  Future<void> toggle(String k, Message item) async {
    final rows = saved(k);
    if (!rows.any((m) => m.key == item.key)) {
      rows.insert(0, item);
    } else {
      rows.removeWhere((m) => m.key == item.key);
    }
    await put(k, rows.map((m) => jsonEncode(m.toJson())).toList());
  }

  int orderOf(String id) {
    _syncCache();
    var map = _orderMapCache;
    if (map == null) {
      final ord = list('order');
      map = {for (var i = 0; i < ord.length; i++) ord[i]: i};
      _orderMapCache = map;
    }
    return map[id] ?? 100000;
  }

  bool alerts(Message m, {bool? quietNow}) =>
      !(quietNow ?? brief.quiet(DateTime.now())) && !has('mute', m.sourceId);

  List<String> _keywords(String kind) {
    _syncCache();
    return _keywordsCache.putIfAbsent(kind, () {
      final out = <String>[];
      for (final word in list(kind)) {
        final w = word.trim().toLowerCase();
        if (w.isNotEmpty) out.add(w);
      }
      return out;
    });
  }

  bool matches(Message m, String kind) {
    final words = _keywords(kind);
    if (words.isEmpty) return false;
    final title = m.title.toLowerCase();
    for (final w in words) {
      if (title.contains(w)) return true;
    }
    return false;
  }

  List<Message> filter(
      List<Message> items, String mode, bool Function(Message) unread,
      {String? channel, String search = ''}) {
    final pins = saved('pin'), stars = saved('fav');
    final pinIds = savedKeys('pin'), starIds = savedKeys('fav');
    final followWords = _keywords('follow');
    final blockWords = _keywords('block');
    final query = search.toLowerCase().trim();
    final all = <String, Message>{
      for (final m in [...pins, if (mode == '收藏') ...stars])
        if (channel == m.sourceId ||
            channel == 'daily' && (mode == '收藏' || mode == '置顶'))
          m.key: m,
      for (final m in items) m.key: m,
    };
    final buckets = [<Message>[], <Message>[], <Message>[]];
    for (final m in all.values) {
      final lowerTitle = (query.isNotEmpty ||
              followWords.isNotEmpty ||
              blockWords.isNotEmpty)
          ? m.title.toLowerCase()
          : '';
      if (query.isNotEmpty && !lowerTitle.contains(query)) continue;
      var blocked = false;
      for (final w in blockWords) {
        if (lowerTitle.contains(w)) {
          blocked = true;
          break;
        }
      }
      if (blocked) continue;
      final pin = pinIds.contains(m.key);
      final star = starIds.contains(m.key);
      var follow = false;
      for (final w in followWords) {
        if (lowerTitle.contains(w)) {
          follow = true;
          break;
        }
      }
      if (switch (mode) {
        '未读' => !unread(m),
        '收藏' => !star,
        '关注' => !follow,
        '置顶' => !pin,
        _ => false,
      }) {
        continue;
      }
      buckets[pin
              ? 0
              : follow
                  ? 1
                  : 2]
          .add(m);
    }
    return buckets.expand((v) => v).toList();
  }
}
