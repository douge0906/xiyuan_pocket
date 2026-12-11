import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PocketNote {
  const PocketNote(
      {required this.id,
      required this.text,
      required this.updated,
      this.title,
      this.pinned = false});

  final String id;
  final String text;
  final String? title;
  String get heading => title ?? text.split('\n').first;
  String get body => title == null ? text.split('\n').skip(1).join('\n') : text;
  final DateTime updated;
  final bool pinned;

  PocketNote withPin(bool value) => PocketNote(
      id: id, title: title, text: text, updated: updated, pinned: value);

  Map<String, Object> toJson() => {
        'id': id,
        'text': text,
        if (title != null) 'title': title!,
        'updated': updated.toIso8601String(),
        'pinned': pinned,
      };

  factory PocketNote.fromJson(Map<String, dynamic> json) => PocketNote(
        id: json['id'] as String,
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
      _read(await SharedPreferences.getInstance());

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
    return notes..sort((left, right) => left.pinned != right.pinned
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
          {String? title, PocketNote? existing}) =>
      _write((notes) {
        final content = text.trim();
        if (content.isEmpty && (title?.trim().isEmpty ?? true)) {
          throw ArgumentError('内容不能为空');
        }
        final now = DateTime.now();
        final index = notes.indexWhere((note) => note.id == existing?.id);
        if (existing != null && index == -1) throw StateError('记事已删除');
        final note = PocketNote(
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
      });

  static Future<List<PocketNote>> togglePin(PocketNote note) => _write((notes) {
        final index = notes.indexWhere((item) => item.id == note.id);
        if (index != -1) {
          notes[index] = notes[index].withPin(!notes[index].pinned);
        }
      });

  static Future<List<PocketNote>> remove(PocketNote note) =>
      _write((notes) => notes.removeWhere((item) => item.id == note.id));

  static Future<List<PocketNote>> restore(PocketNote note) => _write((notes) {
        if (!notes.any((item) => item.id == note.id)) notes.add(note);
      });
}
