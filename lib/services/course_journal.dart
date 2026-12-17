import 'dart:convert';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'course_evaluation.dart';
import 'course_flow.dart';
import 'storage_service.dart';

/// An account + task specific checkpoint. No token, school response or
/// questionnaire is persisted. Old full signatures are read for migration.
class CourseJournal {
  CourseJournal.memory()
      : _prefs = null,
        _key = '';
  CourseJournal._(this._prefs, this._key);

  final SharedPreferences? _prefs;
  final String _key;
  bool damaged = false;
  final entries = <String, dynamic>{};
  Future<void> _tail = Future.value();

  static Future<CourseJournal> open(CourseList list) async {
    final prefs = await SharedPreferences.getInstance();
    final owner = list.snapshot['owner'];
    if (owner is! String ||
        owner.isEmpty ||
        StorageService.accountKey(prefs) != _digest('academic|$owner')) {
      throw '当前账号已变化。';
    }
    final key = StorageService.scopedKey(prefs, 'eval_review_${list.task.id}');
    final journal = CourseJournal._(prefs, key);
    final json = prefs.getString(key);
    if (json != null) {
      try {
        final stored = jsonDecode(json) as Map;
        for (final row in list.rows) {
          final saved = stored[row['key']];
          if (saved is Map<String, dynamic>) {
            if (saved['state'] == '已核对' &&
                (row['done'] != true ||
                    row['band'] != saved['band'] ||
                    ((double.tryParse(row['score'].toString()) ?? -1) * 100)
                            .round() !=
                        saved['score'])) {
              continue;
            }
            journal.entries[row['key']] = saved;
          }
        }
      } catch (_) {
        journal.entries.clear();
        journal.damaged = true;
      }
    }
    return journal;
  }

  static String _digest(String signature) =>
      base64Url.encode(SHA256Digest().process(utf8.encode(signature)));

  static bool sameForm(Map saved, JsonMap form) =>
      saved['sig'] == form['sig'] || saved['sig'] == _digest(form['sig']);

  static bool unchanged(JsonMap row, Map saved) =>
      row['band'] == saved['band'] &&
      row['done'] == saved['wasDone'] &&
      row['raw']['commit_time'] == saved['commit'] &&
      (!saved.containsKey('id') || saved['id'] == row['raw']['id']) &&
      (!saved.containsKey('oldScore') || saved['oldScore'] == row['score']);

  void record(CourseDraft draft, String state, {JsonMap? baseline}) {
    final row = baseline ?? draft.row;
    final moved = row['band'] != draft.row['band'];
    final verified = state == '已核对';
    entries[row['key']] = {
      'state': state,
      'at': DateTime.now()
          .toIso8601String()
          .substring(0, 16)
          .replaceFirst('T', ' '),
      'score': draft.plan.total,
      'band': draft.row['band'],
      if (!verified) ...{
        'sig': _digest(draft.form['sig']),
        'indices': draft.plan.indices,
        'comment': draft.comment,
        'wasDone': !moved && row['done'] == true,
        if (!moved) ...{
          'id': row['raw']['id'],
          'commit': row['raw']['commit_time'],
          'oldScore': row['score']
        },
      }
    };
  }

  void clearDrafts() {
    entries.removeWhere((_, e) => e['state'] != '已核对');
  }

  // Serialise writes so a slow autosave cannot restore an old draft over a
  // newer result. Callers await the pending checkpoint before a school write.
  Future<void> persist() {
    final prefs = _prefs;
    if (prefs == null) return Future.value();
    final data = jsonEncode(entries);
    final pending = _tail.then((_) async {
      if (!await prefs.setString(_key, data)) throw '本机草稿保存失败，请稍后重试。';
    });
    _tail = pending.catchError((Object _) {});
    return pending;
  }
}
