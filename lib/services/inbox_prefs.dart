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
  InboxPrefs(this.prefs, this.key, this.brief);
  static Future<InboxPrefs> load() async {
    final p = await SharedPreferences.getInstance();
    return InboxPrefs(
        p, StorageService.scopedKey(p, 'inbox_v1'), await BriefPrefs.load());
  }

  bool get current => key == StorageService.scopedKey(prefs, 'inbox_v1');
  List<String> list(String k) => prefs.getStringList('${key}_$k') ?? [];
  int number(String k, int fallback) => prefs.getInt('${key}_$k') ?? fallback;
  Future<void> put(String k, Object value) async {
    if (!current) return;
    if (value is int) {
      await prefs.setInt('${key}_$k', value);
    } else {
      await prefs.setStringList('${key}_$k', value as List<String>);
    }
    revision.value++;
  }

  bool has(String k, String id) => list(k).contains(id);
  Future<void> flip(String k, String id) async {
    final v = list(k).toList();
    if (!v.remove(id)) v.add(id);
    await put(k, v);
  }

  List<Message> saved(String k) {
    final items = <Message>[];
    for (final raw in list(k)) {
      try {
        items.add(Message.fromJson(jsonDecode(raw)));
      } catch (_) {
        continue;
      }
    }
    return items;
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
    final i = list('order').indexOf(id);
    return i < 0 ? 100000 : i;
  }

  bool alerts(Message m) =>
      !brief.quiet(DateTime.now()) && !has('mute', m.sourceId);
  List<Message> filter(
      List<Message> items, String mode, bool Function(Message) unread,
      {String? channel, String search = ''}) {
    final pin = saved('pin'), fav = saved('fav');
    final all = <String, Message>{
      for (final m in [...pin, ...fav])
        if ((mode == '收藏' || pin.any((p) => m.key == p.key)) &&
            (channel == m.sourceId || channel == 'daily' && mode == '收藏') &&
            m.title.toLowerCase().contains(search.trim().toLowerCase()))
          m.key: m,
      for (final m in items) m.key: m
    };
    bool matches(Message m, String k) =>
        list(k).any((v) => m.title.toLowerCase().contains(v.toLowerCase()));
    final buckets = [<Message>[], <Message>[], <Message>[]];
    for (final m in all.values) {
      if (matches(m, 'block') ||
          mode == '未读' && !unread(m) ||
          mode == '收藏' && !fav.any((v) => v.key == m.key) ||
          mode == '关注' && !matches(m, 'follow')) {
        continue;
      }
      buckets[pin.any((p) => p.key == m.key)
              ? 0
              : matches(m, 'follow')
                  ? 1
                  : 2]
          .add(m);
    }
    return buckets.expand((v) => v).toList();
  }
}
