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
  bool matches(Message m, String kind) {
    final title = m.title.toLowerCase();
    return list(kind).any((word) =>
        word.trim().isNotEmpty && title.contains(word.toLowerCase().trim()));
  }

  List<Message> filter(
      List<Message> items, String mode, bool Function(Message) unread,
      {String? channel, String search = ''}) {
    final pins = saved('pin'), stars = saved('fav');
    final pinIds = pins.map((v) => v.key).toSet(),
        starIds = stars.map((v) => v.key).toSet();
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
      if (query.isNotEmpty && !m.title.toLowerCase().contains(query)) continue;
      final pin = pinIds.contains(m.key),
          star = starIds.contains(m.key),
          follow = matches(m, 'follow');
      if (matches(m, 'block') ||
          switch (mode) {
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
