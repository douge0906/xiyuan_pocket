part of 'chaoxing_sync_service.dart';

class LearningPlan {
  LearningPlan._();

  static const _deleted = 'learning_removed_v3';
  static Future<void>? _writes;

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final result = (_writes ?? Future<void>.value()).then((_) => action());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _writes = tail;
    tail.then((_) {
      if (identical(_writes, tail)) _writes = null;
    });
    return result;
  }

  static String _hash(String value) => base64Url
      .encode(SHA256Digest().process(Uint8List.fromList(utf8.encode(value))));

  static String _owner(SharedPreferences prefs) =>
      _hash(prefs.getString(ChaoxingSyncService._kAccount)?.trim() ?? '');

  static String workId(String owner, String id) =>
      '${Todo.learningPrefix}$owner|$id';
  static String examId(String owner, String id) => 'chaoxing|v3|$owner|$id';

  static bool _removed(Set<String> deleted, String owner, CxTaskRow row) {
    final key = '$owner|${row.type}|';
    if (row.id != row.titleKey && deleted.contains(_hash('$key${row.id}'))) {
      return true;
    }
    if (row.titleKey.isEmpty) return false;
    final batch = '$key${row.titleKey}|${row.deadline?.millisecondsSinceEpoch}';
    return deleted.contains(_hash('fallback-v2|$batch')) ||
        (row.id == row.titleKey && deleted.contains(_hash('$key${row.id}')));
  }

  static Future<void> remove(CxTaskRow row) => _serialize(() async {
        final prefs = await SharedPreferences.getInstance();
        final owner = row.owner;
        if (owner.isEmpty || owner != _owner(prefs)) throw StateError('账号已变化');
        final deleted = (prefs.getStringList(_deleted) ?? <String>[]).toSet();
        final key = '$owner|${row.type}|';
        if (row.id == row.titleKey && row.titleKey.isNotEmpty) {
          final batch =
              '$key${row.titleKey}|${row.deadline?.millisecondsSinceEpoch}';
          deleted.add(_hash('fallback-v2|$batch'));
        } else {
          deleted.add(_hash('$key${row.id}'));
        }
        if (!await prefs.setStringList(_deleted, deleted.toList())) {
          throw StateError('移除记录保存失败');
        }
        final works = await ChaoxingSyncService._rawRows(
            'work', ChaoxingSyncService._kWorks);
        final exams = await ChaoxingSyncService._rawRows(
            'exam', ChaoxingSyncService._kExamsCache);
        await ChaoxingSyncService._saveRows(
            prefs,
            owner,
            works.where((item) => !_removed(deleted, owner, item)),
            exams.where((item) => !_removed(deleted, owner, item)));
        if (row.isExam) {
          await ExamStorage.mergeChaoxing([],
              retired: {examId(owner, row.id), 'chaoxing|${row.id}'});
          await WidgetSyncService.syncExamWidget();
        } else {
          await TodoRepository.instance.editLearning((tasks) {
            tasks.removeWhere((task) =>
                task.id == workId(owner, row.id) || _legacyKey(task) == row.id);
          });
        }
        ChaoxingSyncService.revision.value++;
      });

  static Future<void> removeWork(Todo todo) async {
    final rows = await ChaoxingSyncService.works();
    final row = rows.where((entry) => entry.todo?.id == todo.id).firstOrNull;
    if (row != null) return remove(row);
    final parts = todo.id.split('|');
    if (!todo.isLearningWork || parts.length < 3) throw StateError('记录已变化');
    final owner = parts[1];
    final id = parts.skip(2).join('|');
    final prefs = await SharedPreferences.getInstance();
    if (owner == _owner(prefs)) {
      return remove(CxTaskRow(
          id: id,
          owner: owner,
          title: todo.title,
          courseName: '',
          type: 'work',
          status: LearningTasks.pending));
    }
    await _serialize(() async {
      final deleted = (prefs.getStringList(_deleted) ?? <String>[]).toSet()
        ..add(_hash('$owner|work|$id'));
      if (!await prefs.setStringList(_deleted, deleted.toList())) {
        throw StateError('移除记录保存失败');
      }
      await TodoRepository.instance.editLearning(
          (tasks) => tasks.removeWhere((task) => task.id == todo.id));
      ChaoxingSyncService.revision.value++;
    });
  }

  static Future<void> setCompleted(Todo todo, bool value, DateTime day) =>
      _edit(
          todo,
          (current) => current.copyWith(
                completed: value,
                completedDay: value ? Todo.dayKeyOf(day) : null,
                clearCompletedDay: !value,
              ));

  static Future<void> reschedule(Todo todo, DateTime first, DateTime last,
          {bool followDeadline = false}) =>
      _edit(todo, (current) {
        final start = DateUtils.dateOnly(first);
        final end = DateUtils.dateOnly(last);
        final due = current.dueAt;
        if (end.isBefore(start) || (due != null && end.isAfter(due))) {
          throw ArgumentError('提醒日期超出截止日');
        }
        final next = current.copyWith(
            date: start, learningEnd: end, clearLearningEnd: followDeadline);
        final course = (current.description ?? '')
            .replaceFirst(RegExp(r'(?: · )?(?:暂定)?提醒至 \d{2}-\d{2}$'), '');
        return due == null ? _describe(next, course) : next;
      });

  static Future<void> _edit(Todo todo, Todo Function(Todo) transform) =>
      _serialize(() async {
        final prefs = await SharedPreferences.getInstance();
        final owner = _owner(prefs);
        if (todo.id.startsWith(workId(owner, ''))) {
          final rows = await ChaoxingSyncService._rawRows(
              'work', ChaoxingSyncService._kWorks);
          if (rows.any((row) =>
              workId(owner, row.id) == todo.id &&
              (row.isSubmitted || row.isGraded || row.isOverdue))) {
            throw StateError('作业已结束');
          }
        }
        await TodoRepository.instance.editLearning((tasks) {
          final index = tasks
              .indexWhere((item) => item.isLearningWork && item.id == todo.id);
          if (index < 0) throw StateError('作业已更新');
          tasks[index] = transform(tasks[index]);
        });
        ChaoxingSyncService.revision.value++;
      });

  static String? _legacyKey(Todo todo) {
    if (todo.isLearningWork ||
        !todo.id.startsWith(ChaoxingSyncService.todoIdPrefix)) {
      return null;
    }
    return todo.id
        .substring(ChaoxingSyncService.todoIdPrefix.length)
        .replaceFirst(RegExp(r'_\d{8}$'), '');
  }

  static Todo _describe(Todo task, String course) {
    final due = task.dueAt;
    final end = task.lastLearningDay;
    String two(int value) => value.toString().padLeft(2, '0');
    final description = [
      if (course.isNotEmpty) course,
      if (due != null)
        '截止 ${two(due.month)}-${two(due.day)} ${two(due.hour)}:${two(due.minute)}'
      else
        '${task.hasEstimatedEnd ? "暂定提醒至" : "提醒至"} ${two(end.month)}-${two(end.day)}',
    ].join(' · ');
    return task.copyWith(description: description);
  }

  static Future<({int added, int removed})> _project(
    String owner,
    Iterable<CxTaskRow> works,
    Set<String> deleted,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    await ChaoxingSyncService._loadSuppressed();
    final suppressed = ChaoxingSyncService._suppressed
        .map((key) => key.replaceFirst(RegExp(r'_\d{8}@\d{8}$'), ''))
        .toSet();
    return TodoRepository.instance.editLearning((tasks) {
      var added = 0;
      var removed = 0;
      final byKey = <String, List<Todo>>{};
      final prefix = workId(owner, '');
      for (final task in tasks) {
        final key = task.id.startsWith(prefix)
            ? task.id.substring(prefix.length)
            : _legacyKey(task);
        if (key != null) (byKey[key] ??= []).add(task);
      }
      final discard = <Todo>{};
      final write = <Todo>[];
      for (final row in works) {
        if (row.id.isEmpty || row.title.trim().isEmpty) continue;
        final previous = byKey[row.id] ?? const <Todo>[];
        final id = workId(owner, row.id);
        if (_removed(deleted, owner, row) ||
            suppressed.contains('chaoxing_${row.id}')) {
          discard.addAll(previous);
          continue;
        }
        if (row.status == LearningTasks.unknown) continue;
        if (row.status != LearningTasks.pending) {
          discard.addAll(previous.where((task) => !task.completed));
          removed += previous.where((task) => !task.completed).length;
          continue;
        }
        final old = previous.where((task) => task.completed).firstOrNull ??
            previous.where((task) => task.isLearningWork).firstOrNull ??
            previous.firstOrNull;
        final due = row.deadline ?? old?.dueAt;
        var start = old?.isLearningWork == true ? old!.date : today;
        if (due != null && due.isBefore(start)) start = DateUtils.dateOnly(due);
        final base = old ?? Todo(id: id, title: '', date: start);
        final task = base.copyWith(
          id: id,
          title: '【学习通】${row.title.trim()}',
          date: start,
          dueAt: due,
          clearRepeat: true,
          completedDay:
              base.completed ? base.completedDay ?? base.dayKey : null,
        );
        final next = _describe(task, row.courseName);
        if (old == null) added++;
        if (previous.length == 1 && jsonEncode(old) == jsonEncode(next)) {
          continue;
        }
        discard.addAll(previous);
        write.add(next);
      }
      tasks.removeWhere(discard.contains);
      tasks.addAll(write);
      return (added: added, removed: removed);
    });
  }
}
