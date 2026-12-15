import 'dorm_service.dart';
import 'brief_prefs.dart';
import 'textbook_storage.dart';
import 'exam_storage.dart';
import 'study_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'storage_service.dart';
import 'login_sync_progress.dart';
import 'course_storage.dart';
import 'chaoxing/chaoxing_sync_service.dart';

class SyncPolicy {
  final SharedPreferences prefs;
  final String prefix;
  SyncPolicy._(this.prefs, this.prefix);
  static Future<SyncPolicy> load() async {
    final p = await SharedPreferences.getInstance();
    return SyncPolicy._(p, StorageService.scopedKey(p, 'sync_policy'));
  }

  bool get current => prefix == StorageService.scopedKey(prefs, 'sync_policy');
  static const learning = 'chaoxing';
  static Map<String, String> get labels => {
        for (final e in LoginSyncProgress.order) e.name: e.title,
        learning: '学习通'
      };
  String key(String name) => '${prefix}_$name';
  bool flag(String name, [bool fallback = false]) =>
      prefs.getBool(key(name)) ?? fallback;
  Future<bool> toggle(String name, bool v) => prefs.setBool(key(name), v);
  bool login(String id) => flag('login_$id', id != learning);
  int interval(String id) =>
      prefs.getInt(key('interval_$id')) ??
      (id == 'study'
          ? 1440
          : id == learning
              ? 30
              : 0);
  final _cached = <String, DateTime?>{};
  Future<void> includeSnapshots() async {
    final card = await BriefPrefs.load();
    final dorm = await DormStore.load(publish: false);
    final point = dorm == null
        ? null
        : (await DormService.loadElecPoints(dorm: dorm)).lastOrNull;
    _cached.addAll({
      'grades': DateTime.tryParse(
          (await StorageService.loadGradeCache())?['saved_at'].toString() ??
              ''),
      'exams': await ExamStorage.loadUpdatedAt(),
      'study': await StudyStore.loadUpdatedAt(),
      'textbooks': await TextbookStorage.loadUpdatedAt(),
      'card': card.balanceAt,
      'elec': point?.time,
      learning: await ChaoxingSyncService.lastSyncAt()
    });
  }

  DateTime? last(String id) {
    final managed = DateTime.tryParse(prefs.getString(key('last_$id')) ?? '');
    final local = _cached[id];
    return managed == null || local != null && local.isAfter(managed)
        ? local
        : managed;
  }

  bool failed(String id) {
    final attempted = DateTime.tryParse(prefs.getString(key('try_$id')) ?? '');
    return flag('failed_$id') &&
        (attempted == null || last(id)?.isAfter(attempted) != true);
  }

  bool due(String id, DateTime now) {
    final raw = prefs.getString(key('try_$id'));
    final attempted = DateTime.tryParse(raw ?? '');
    final lastOk = last(id);
    final t = attempted == null || lastOk != null && lastOk.isAfter(attempted)
        ? lastOk
        : attempted;
    return t == null ||
        t.isAfter(now) ||
        now.difference(t).inMinutes >= interval(id);
  }

  Future<void> record(String id, bool ok) async {
    final at = DateTime.now().toIso8601String();
    await toggle('failed_$id', !ok);
    await prefs.setString(key('try_$id'), at);
    if (ok) await prefs.setString(key('last_$id'), at);
  }

  Future<bool> networkAllowed() async {
    if (kIsWeb || !flag('wifi')) return true;
    try {
      return await const MethodChannel('wxxy/sync')
              .invokeMethod<bool>('wifi') ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> automatic({required bool loginEvent}) async {
    if (!await networkAllowed()) return {};
    await includeSnapshots();
    final course =
        (await CourseStorage.loadDisplaySettings())['autoUpdateOnLaunch'] !=
            false;
    final cx = await ChaoxingSyncService.enabled();
    final set = <String>{};
    for (final id in labels.keys) {
      if (loginEvent
          ? login(id)
          : (id == 'courses'
                  ? course
                  : id == learning
                      ? cx
                      : flag('launch_$id')) &&
              due(id, DateTime.now())) {
        set.add(id);
      }
    }
    if (!await ChaoxingSyncService.isBound()) set.remove(learning);
    if (await StorageService.accountOwner() == null) {
      set.removeWhere((id) => id != learning);
    }
    return current ? set : {};
  }

  static Future<void> refreshLearning() async {
    final policy = await load();
    if (!await policy.networkAllowed() ||
        !policy.current ||
        !policy.due(learning, DateTime.now())) {
      return;
    }
    final result = await ChaoxingSyncService.syncIfDue(
        minInterval: Duration(minutes: policy.interval(learning)));
    if (result != null && policy.current) {
      await policy.record(learning, result.error == null);
    }
  }
}
