import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'storage_service.dart';

class BriefPrefs {
  static final revision = ValueNotifier(0);
  static const defaults = {
    'grade': 1,
    'exam': 7,
    'elec': 10,
    'days': 3,
    'card': 10,
    'work': 2,
    'start': -1,
    'end': 420,
    'auto': 1
  };
  final SharedPreferences prefs;
  final String key;
  BriefPrefs._(this.prefs, this.key);
  static Future<BriefPrefs> load() async {
    final p = await SharedPreferences.getInstance();
    return BriefPrefs._(p, StorageService.scopedKey(p, 'brief_v1'));
  }

  int operator [](String id) => prefs.getInt('${key}_$id') ?? defaults[id]!;
  Future<void> set(String id, int value) async {
    await prefs.setInt('${key}_$id', value);
    revision.value++;
  }

  bool quiet(DateTime now) {
    final a = this['start'], b = this['end'], n = now.hour * 60 + now.minute;
    return a >= 0 && (a < b ? n >= a && n < b : n >= a || n < b);
  }

  DateTime? boundary(DateTime now) {
    if (this['start'] < 0) return null;
    final times = [
      for (final d in [0, 1])
        for (final m in [this['start'], this['end']])
          DateTime(now.year, now.month, now.day + d, 0, m)
    ]..sort();
    return times.firstWhere((t) => t.isAfter(now));
  }

  static const targets = [
    'card',
    'electricity',
    'grade_push',
    'exam_query',
    'chaoxing_sync'
  ];
  Future<void> snooze(String id, String stamp, DateTime until) async {
    await prefs.setString(
        '${key}_later_$id', jsonEncode([stamp, until.millisecondsSinceEpoch]));
    revision.value++;
  }

  DateTime? postponed(String id, {String? stamp}) {
    final raw = prefs.getString('${key}_later_$id');
    if (raw == null) return null;
    try {
      final entry = jsonDecode(raw);
      if (entry is List &&
          entry.length == 2 &&
          entry.last is int &&
          (stamp == null || entry.first == stamp)) {
        return DateTime.fromMillisecondsSinceEpoch(entry.last as int);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  bool hidden(String id, String stamp, DateTime now) =>
      dismissed(id, stamp) ||
      (postponed(id, stamp: stamp)?.isAfter(now) ?? false);
  bool dismissed(String id, String stamp) =>
      prefs.getString('${key}_done_$id') == stamp;
  Future<void> dismiss(String id, String stamp) async {
    await prefs.setString('${key}_done_$id', stamp);
    revision.value++;
  }

  Future<void> restore() async {
    for (final k in prefs.getKeys().where(
        (k) => k.startsWith('${key}_done_') || k.startsWith('${key}_later_'))) {
      await prefs.remove(k);
    }
    revision.value++;
  }

  DateTime? get balanceAt =>
      DateTime.tryParse(prefs.getString('${key}_card_time') ?? '');
  static Future<void> balanceSaved(SharedPreferences p) async {
    await p.setString('${StorageService.scopedKey(p, 'brief_v1')}_card_time',
        DateTime.now().toIso8601String());
    revision.value++;
  }

  static String signature(Iterable<Object?> fields) =>
      jsonEncode(fields.map((v) => v.toString()).toList());
}
