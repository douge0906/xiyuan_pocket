import 'package:flutter/material.dart';
import '../models/course_model.dart';
import '../models/todo.dart';
import '../repositories/todo_repository.dart';
import 'app_locale.dart';
import 'course_storage.dart';
import 'exam_storage.dart';
import 'storage_service.dart';

/// 校历、待办日历与今日提醒共用本机日程的读取逻辑。缺失的来源不影响其他来源。
class StudyAgenda {
  StudyAgenda(
      {required this.start,
      this.courses = const [],
      this.todos = const [],
      this.exams = const [],
      this.unavailable = const []});
  final DateTime start;
  final List<Course> courses;
  final List<Todo> todos;
  final List<Map<String, dynamic>> exams;
  final List<String> unavailable;
  static Future<StudyAgenda> load() => _load(includeExams: true);
  static Future<StudyAgenda> loadTasks() => _load(includeExams: false);

  static Future<StudyAgenda> _load({required bool includeExams}) async {
    final epoch = StorageService.accountRevision.value;
    var start = CourseStorage.defaultSemesterStart(DateTime.now());
    List<Course> courses = [];
    List<Todo> todos = [];
    List<Map<String, dynamic>> exams = [];
    final missing = <String>[];
    try {
      final snap = await CourseStorage.loadActiveSnapshot();
      courses = snap.courses;
      start = snap.semesterStart ?? start;
    } catch (_) {
      missing.add('课表');
    }
    if (includeExams) {
      try {
        exams = await ExamStorage.loadExams();
      } catch (_) {
        missing.add('考试');
      }
    }
    try {
      todos = await TodoRepository.instance.getAll();
    } catch (_) {
      missing.add('待办');
    }
    if (epoch != StorageService.accountRevision.value) {
      return StudyAgenda(start: start);
    }
    return StudyAgenda(
        start: start,
        courses: courses,
        todos: todos,
        exams: exams,
        unavailable: missing);
  }

  List<Course> lessonsOn(DateTime date) {
    final week = CourseStorage.scheduledWeek(date, start);
    if (week == 0) return const [];
    return courses.where((c) => c.occursOn(date.weekday, week)).toList()
      ..sort((a, b) => a.startSlot.compareTo(b.startSlot));
  }

  List<String> day(DateTime date) {
    final lessons = lessonsOn(date);
    return [
      for (final e in exams)
        if (DateUtils.isSameDay(
            ExamStorage.parseDate(e['date']?.toString()), date))
          [S.tr('考试'), e['start_time'], e['name'], e['classroom']]
              .whereType<String>()
              .where((v) => v.isNotEmpty)
              .join(' · '),
      for (final c in lessons)
        [
          S.trArgs('第 {a}–{b} 节', {'a': c.startSlot, 'b': c.endSlot}),
          c.name,
          c.classroom
        ].where((v) => v.isNotEmpty).join(' · '),
      for (final t in todos)
        if ((!t.id.startsWith('course_') || t.courseEdited) &&
            t.occursOn(date) &&
            !t.isDoneOn(date))
          '${S.tr('待办')} · ${t.title}'
    ];
  }
}
