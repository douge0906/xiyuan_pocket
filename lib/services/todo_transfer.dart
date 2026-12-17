import 'dart:convert';
import '../models/todo.dart';

abstract final class TodoTransfer {
  static bool manual(Todo t) =>
      !t.isLearningWork &&
      !t.id.startsWith('course_') &&
      !t.id.startsWith('chaoxing_');
  static String encode(Iterable<Todo> rows) => jsonEncode({
        'format': 'xiyuan.todos.1',
        'items': [
          for (final v in rows)
            if (manual(v)) v.toJson()
        ]
      });
  static List<Todo> decode(List<int> bytes) {
    const invalid = FormatException('不支持的待办备份');
    if (bytes.length > 4 * 1024 * 1024) {
      throw invalid;
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map ||
        data['format'] != 'xiyuan.todos.1' ||
        data['items'] is! List) {
      throw invalid;
    }
    final result = <Todo>[], keys = <String>{};
    for (final v in data['items']) {
      if (v is! Map<String, dynamic> ||
          v['date'] is! String ||
          DateTime.tryParse(v['date']) == null ||
          v['title'] is! String ||
          v['id'] is! String) {
        throw invalid;
      }
      final t = Todo.fromJson(v);
      if (t.id.trim().isEmpty ||
          t.title.trim().isEmpty ||
          !manual(t) ||
          !keys.add(t.compositeKey) ||
          t.extraLeads.any((a) => a < 0 || a > 1440) ||
          t.date.year < 1900 ||
          t.date.year > 2200 ||
          (t.repeatType != null && !t.isRepeating) ||
          (v['reminderTime'] != null && t.reminderTime == null)) {
        throw invalid;
      }
      result.add(t);
    }
    return result;
  }
}
