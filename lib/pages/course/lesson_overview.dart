import 'package:flutter/material.dart';
import '../../models/course_model.dart';
import '../../models/todo.dart';
import '../../models/course_table.dart';
import '../../services/course_link.dart';
import '../../services/course_storage.dart';
import '../../services/notebook_store.dart';
import '../../services/exam_storage.dart';
import '../../services/storage_service.dart';
import '../../repositories/todo_repository.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../tools/notebook_page.dart';
import '../study_links.dart';
import '../tools/exam_query_page.dart';
import '../tools/textbook_page.dart';
import '../tools/resource_center_page.dart';

/// 同一课程可在课表中出现多次。使用调课后实际生效的周次和停课例外。
List<(DateTime, Course)> nextLessons(
    CourseTable table, Course course, DateTime now) {
  final start = CourseStorage.mondayOf(
      table.semesterStart ?? CourseStorage.defaultSemesterStart(now));
  final slots = table.courses
      .where((c) => c.name == course.name && c.teacher == course.teacher)
      .toList()
    ..sort((a, b) => a.startSlot.compareTo(b.startSlot));
  final today = DateUtils.dateOnly(now);
  final results = <(DateTime, Course)>[];
  for (int d = 0;
      d < CourseStorage.maxTeachingWeek * 7 && results.length < 4;
      d++) {
    final date = DateUtils.addDaysToDate(start, d);
    if (date.isBefore(today)) continue;
    for (final lesson in slots) {
      if (lesson.occursOn(date.weekday, d ~/ 7 + 1)) {
        results.add((date, lesson));
      }
    }
  }
  return results.take(4).toList();
}

class LessonOverview extends StatefulWidget {
  const LessonOverview(this.course, {super.key});
  final Course course;
  @override
  State<LessonOverview> createState() => _Overview();
}

class _Overview extends State<LessonOverview> {
  CourseTable? table;
  List<PocketNote> notes = [];
  List<Todo> tasks = [];
  List<String> exams = [];
  String? error;
  String warning = '';
  final epoch = StorageService.accountRevision.value;
  int _seq = 0;
  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    if (epoch != StorageService.accountRevision.value) {
      setState(() {
        error = '账号已切换，请重新打开课程';
        table = null;
      });
      return;
    }
    try {
      final t = await CourseStorage.activeTable();
      final link = CourseLink.forLesson(t.id, widget.course);
      final warnings = <String>[];
      Future<List<T>> available<T>(
          String label, Future<List<T>> Function() read) async {
        try {
          return await read();
        } catch (_) {
          warnings.add(label);
          return <T>[];
        }
      }

      final stored = await available('笔记', () => NotebookStore.read());
      final todos =
          await available('待办', () => TodoRepository.instance.getAll());
      final upcoming =
          await available('考试', () => ExamStorage.upcomingExamDays());
      if (!mounted || seq != _seq) return;
      setState(() {
        table = t;
        error = null;
        warning = warnings.join('、');
        notes =
            stored.where((n) => link.matches(n.course, n.courseRef)).toList();
        tasks = todos
            .where((n) =>
                link.matches(n.linkedCourse, n.courseRef) &&
                (!n.completed || n.isRepeating))
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
        exams = [
          for (final e in upcoming)
            if (e.name.trim() == widget.course.name.trim())
              ['${e.date.month}/${e.date.day}', e.startTime, e.classroom]
                  .where((v) => v.isNotEmpty)
                  .join(' · ')
        ];
      });
    } catch (_) {
      if (mounted && seq == _seq) setState(() => error = '本机数据暂时无法读取');
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  Widget section(String title, List<String> rows, String empty, IconData icon,
          {VoidCallback? add, VoidCallback? more}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
              radius: AppTheme.radiusLg,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Icon(icon, size: 19, color: context.actionColor),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(title,
                              style: const TextStyle(
                                  fontSize: AppTheme.fontTitle,
                                  fontWeight: FontWeight.w700))),
                      if (add != null)
                        IconButton(
                            tooltip: '新增$title',
                            onPressed: add,
                            icon: const Icon(Icons.add)),
                      if (more != null)
                        IconButton(
                            tooltip: '全部$title',
                            onPressed: more,
                            icon: const Icon(Icons.chevron_right))
                    ]),
                    for (final line in rows.isEmpty ? [empty] : rows)
                      Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(line,
                              style: TextStyle(
                                  color: context.textSecondary,
                                  fontSize: AppTheme.fontBody))),
                  ])));
  @override
  Widget build(BuildContext context) {
    final t = table, c = widget.course;
    final link = CourseLink.forLesson(t?.id ?? '', c);
    return StyledPageScaffold(
        appBar: AppBar(
            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: SafeArea(
            child: error != null
                ? Center(
                    child: TextButton(onPressed: _load, child: Text(error!)))
                : t == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(padding: const EdgeInsets.all(16), children: [
                        Text(
                            [t.name, c.teacher]
                                .where((v) => v.isNotEmpty)
                                .join(' · '),
                            style: TextStyle(color: context.textSecondary)),
                        const SizedBox(height: 12),
                        if (warning.isNotEmpty)
                          TextButton(
                              onPressed: _load,
                              child: Text('$warning读取失败，点此重试')),
                        section(
                            '从今天起的课次',
                            [
                              for (final (d, v)
                                  in nextLessons(t, c, DateTime.now()))
                                '${d.month}/${d.day} 周${'一二三四五六日'[d.weekday - 1]} · ${v.startSlot}–${v.endSlot} 节  ${v.classroom}'
                            ],
                            '本学期暂无后续安排',
                            Icons.schedule),
                        section(
                            '课程笔记',
                            [
                              for (final n in notes.take(3))
                                n.heading.isEmpty ? '无标题' : n.heading
                            ],
                            '记录重点或整理错题',
                            Icons.edit_note,
                            add: () async {
                              await openNotebookEditor(context,
                                  course: c.name, courseRef: link.key);
                              if (mounted) _load();
                            },
                            more: () => _open(NotebookPage(
                                course: c.name, courseRef: link.key))),
                        section(
                            '关联待办',
                            [
                              for (final n in tasks)
                                '${n.isRepeating ? '重复' : '${n.date.month}/${n.date.day}'} · ${n.title}'
                            ],
                            '暂时没有未完成的待办',
                            Icons.checklist, add: () async {
                          await openTodoDraft(context,
                              course: c.name, courseRef: link.key);
                          if (mounted) _load();
                        }),
                        section('同名考试', exams, '暂时没有考试安排',
                            Icons.assignment_outlined,
                            add: () => _open(ExamQueryPage(courseName: c.name)),
                            more: () => _open(const ExamQueryPage())),
                        Wrap(spacing: 12, children: [
                          OutlinedButton(
                              onPressed: () =>
                                  _open(TextbookPage(courseName: c.name)),
                              child: const Text('查看教材')),
                          OutlinedButton(
                              onPressed: () =>
                                  _open(ResourceCenterPage(courseName: c.name)),
                              child: const Text('查找资料'))
                        ])
                      ])));
  }
}
