import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PocketNote {
  const PocketNote(
      {required this.id,
      required this.text,
      required this.updated,
      this.category = '',
      this.course = '',
      this.courseRef = '',
      this.image = '',
      this.history = const [],
      this.deleted = false,
      this.draft = false,
      this.title,
      this.pinned = false});

  final String category, course, image, courseRef;
  final bool deleted, draft;
  final List<({String title, String body, String at})> history;
  final String id;
  final String text;
  final String? title;
  String get heading => title ?? text.split('\n').first;
  String get body => title == null ? text.split('\n').skip(1).join('\n') : text;
  final DateTime updated;
  final bool pinned;

  PocketNote withPin(bool value, {bool? trash}) => PocketNote(
      history: history,
      category: category,
      course: course,
      courseRef: courseRef,
      image: image,
      deleted: trash ?? deleted,
      draft: draft,
      id: id,
      title: title,
      text: text,
      updated: updated,
      pinned: value);

  Map<String, Object> toJson() => {
        'id': id,
        if (history.isNotEmpty)
          'history': [
            for (final h in history)
              {'title': h.title, 'body': h.body, 'at': h.at}
          ],
        'category': category,
        'course': course,
        if (courseRef.isNotEmpty) 'courseRef': courseRef,
        if (image.isNotEmpty) 'image': image,
        if (deleted) 'deleted': true,
        if (draft) 'draft': true,
        'text': text,
        if (title != null) 'title': title!,
        'updated': updated.toIso8601String(),
        'pinned': pinned,
      };

  factory PocketNote.fromJson(Map<String, dynamic> json) => PocketNote(
        id: json['id'] as String,
        history: [
          if (json['history'] is List)
            for (final h in (json['history'] as List).take(5))
              if (h is Map &&
                  h['title'] is String &&
                  h['body'] is String &&
                  h['at'] is String)
                (
                  title: h['title'] as String,
                  body: h['body'] as String,
                  at: h['at'] as String
                )
        ],
        category: json['category']?.toString() ?? '',
        courseRef: json['courseRef']?.toString() ?? '',
        course: json['course']?.toString() ?? '',
        image: json['image']?.toString() ?? '',
        deleted: json['deleted'] == true,
        draft: json['draft'] == true,
        text: json['text'] as String,
        title: json['title'] as String?,
        updated: DateTime.parse(json['updated'] as String),
        pinned: json['pinned'] == true,
      );
}

class NotebookStore {
  NotebookStore._();

  static const _key = 'notebook_items_v1';
  static Future<void>? _queue;

  static Future<List<PocketNote>> read() async =>
      _read(await SharedPreferences.getInstance())
          .where((e) => !e.deleted && !e.draft)
          .toList();
  static Future<List<PocketNote>> hidden() async =>
      _read(await SharedPreferences.getInstance())
          .where((e) => e.deleted || e.draft)
          .toList();

  /// 不导出草稿、回收站、历史旧文本。批量导入始终保留同 ID 的本机副本。
  static String backup(List<PocketNote> rows) => jsonEncode({
        'format': 'xiyuan.notes.1',
        'notes': [
          for (final n in rows)
            if (!n.deleted && !n.draft) (n.toJson()..remove('history'))
        ]
      });
  static List<PocketNote> decodeBackup(List<int> bytes) {
    const invalid = FormatException('请使用掌上锡院导出的记事备份');
    if (bytes.length > 12 * 1024 * 1024) {
      throw const FormatException('单次备份上限为 12 MB');
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map ||
        data['format'] != 'xiyuan.notes.1' ||
        data['notes'] is! List) {
      throw invalid;
    }
    final notes = <PocketNote>[];
    final ids = <String>{};
    for (final row in data['notes']) {
      if (row is! Map<String, dynamic> ||
          row['id'] is! String ||
          row['text'] is! String ||
          row['updated'] is! String ||
          (row['title'] != null && row['title'] is! String) ||
          row.containsKey('history')) {
        throw invalid;
      }
      final n = PocketNote.fromJson(row);
      if (n.id.trim().isEmpty ||
          n.id.startsWith('draft:') ||
          n.draft ||
          n.deleted ||
          !ids.add(n.id)) {
        throw invalid;
      }
      if (n.image.isNotEmpty && base64Decode(n.image).length > 450000) {
        throw invalid;
      }
      notes.add(n);
    }
    return notes;
  }

  static Future<int> merge(List<PocketNote> imported) async {
    int added = 0;
    await _write((notes) {
      final ids = notes.map((n) => n.id).toSet();
      for (final n in imported) {
        if (!n.draft && !n.deleted && ids.add(n.id)) {
          notes.add(n);
          added++;
        }
      }
    });
    return added;
  }

  /// 只改动选择时仍处于相同状态且未再次编辑的项目。
  static Future<List<PocketNote>> batch(List<PocketNote> selected,
          {bool purge = false}) =>
      _write((notes) {
        final snapshot = {for (final n in selected) n.id: n};
        bool same(PocketNote n) {
          final v = snapshot[n.id];
          return v != null &&
              v.updated == n.updated &&
              v.draft == n.draft &&
              v.deleted == n.deleted;
        }

        if (purge) {
          notes.removeWhere((n) => same(n) && (n.draft || n.deleted));
        } else {
          for (int i = 0; i < notes.length; i++) {
            final n = notes[i];
            if (same(n) && !n.draft) {
              notes[i] = n.withPin(n.pinned, trash: !n.deleted);
            }
          }
        }
      });

  static Future<List<PocketNote>> purge(String id) => _write((notes) =>
      notes.removeWhere((n) => n.id == id && (n.deleted || n.draft)));
  static Future<List<PocketNote>> autosave(PocketNote draft) => _write((notes) {
        if (!draft.draft || !draft.id.startsWith('draft:')) {
          throw ArgumentError('草稿编号无效');
        }
        notes.removeWhere((n) => n.id == draft.id && n.draft);
        notes.add(draft);
      });

  static List<PocketNote> _read(SharedPreferences prefs,
      {List<Object?>? unreadable}) {
    final records = jsonDecode(prefs.getString(_key) ?? '[]') as List;
    final notes = <PocketNote>[];
    for (final entry in records) {
      if (entry is! Map<String, dynamic> ||
          entry['id'] is! String ||
          entry['text'] is! String ||
          (entry['title'] != null && entry['title'] is! String) ||
          entry['updated'] is! String) {
        unreadable?.add(entry);
        continue;
      }
      try {
        notes.add(PocketNote.fromJson(entry));
      } on FormatException {
        unreadable?.add(entry);
      }
    }
    return notes
      ..sort((left, right) => left.pinned != right.pinned
          ? left.pinned
              ? -1
              : 1
          : right.updated.compareTo(left.updated));
  }

  static Future<List<PocketNote>> _write(
      void Function(List<PocketNote>) change) {
    final result = (_queue ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final unreadable = <Object?>[];
      final notes = _read(prefs, unreadable: unreadable);
      change(notes);
      if (!await prefs.setString(_key, jsonEncode([...notes, ...unreadable]))) {
        throw StateError('记事保存失败');
      }
      return read();
    });
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _queue = tail;
    tail.then((_) {
      if (identical(_queue, tail)) _queue = null;
    });
    return result;
  }

  static Future<List<PocketNote>> save(String text,
          {String? title,
          PocketNote? existing,
          String? course,
          String? courseRef,
          String? category,
          String? image,
          String? draftId}) =>
      _write((notes) {
        final content = text.trim();
        if (content.isEmpty && (title?.trim().isEmpty ?? true)) {
          throw ArgumentError('内容不能为空');
        }
        final now = DateTime.now();
        final index = notes.indexWhere((note) => note.id == existing?.id);
        if (existing != null && index == -1) throw StateError('记事已删除');
        if (index >= 0 &&
            (notes[index].deleted ||
                notes[index].updated != existing!.updated)) {
          throw StateError('原笔记已变更');
        }
        final previous = index < 0 ? null : notes[index];
        final history = previous == null
            ? <({String title, String body, String at})>[]
            : [
                if ((previous.text != content ||
                        previous.title != title?.trim()) &&
                    previous.text.length + previous.heading.length <= 32000)
                  (
                    title: previous.heading,
                    body: previous.body,
                    at: previous.updated.toIso8601String()
                  ),
                ...previous.history
              ];
        final note = PocketNote(
          history: history.take(5).toList(),
          category: category ?? existing?.category ?? '',
          course: course ?? existing?.course ?? '',
          courseRef: courseRef ??
              (existing?.course == course || course == null
                  ? existing?.courseRef ?? ''
                  : ''),
          image: image ?? existing?.image ?? '',
          id: existing?.id ?? now.microsecondsSinceEpoch.toString(),
          text: content,
          title: title?.trim(),
          updated: now,
          pinned: index != -1 && notes[index].pinned,
        );
        if (index == -1) {
          notes.add(note);
        } else {
          notes[index] = note;
        }
        notes.removeWhere((n) => n.draft && n.id == draftId);
      });

  static Future<List<PocketNote>> togglePin(PocketNote note) => _write((notes) {
        final index = notes.indexWhere((item) => item.id == note.id);
        if (index != -1) {
          notes[index] = notes[index].withPin(!notes[index].pinned);
        }
      });

  static Future<List<PocketNote>> remove(PocketNote note) => _write((notes) {
        final i = notes.indexWhere((v) => v.id == note.id);
        if (i >= 0) notes[i] = notes[i].withPin(notes[i].pinned, trash: true);
      });

  static Future<List<PocketNote>> restore(PocketNote note) => _write((notes) {
        final i = notes.indexWhere((v) => v.id == note.id);
        if (i < 0) {
          notes.add(note.withPin(note.pinned, trash: false));
        } else if (notes[i].deleted) {
          notes[i] = notes[i].withPin(notes[i].pinned, trash: false);
        }
      });
}
