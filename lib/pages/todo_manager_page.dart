import '../widgets/empty_state_art.dart';
import '../widgets/feature_tip.dart';
import '../widgets/settings_rows.dart';
import '../widgets/action_panel.dart';
import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/todo.dart';
import '../repositories/todo_repository.dart';
import '../services/course_storage.dart';
import '../services/notebook_store.dart';
import 'study_links.dart';
import 'tools/notebook_page.dart';

class TodoPreferencesPage extends StatelessWidget {
  const TodoPreferencesPage({super.key});
  @override
  Widget build(BuildContext context) => StyledPageScaffold(
      appBar: AppBar(
          backgroundColor: context.styledBarColor,
          scrolledUnderElevation: 0,
          centerTitle: true,
          title: const Text('默认待办提醒')),
      body: FutureBuilder<SharedPreferences>(
          future: SharedPreferences.getInstance(),
          builder: (ctx, s) {
            final p = s.data;
            if (p == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(padding: const EdgeInsets.all(16), children: [
              SettingsCard(
                  children: settingsWithDividers(context, [
                for (final n in [-1, 0, 5, 10, 15, 30, 60, 120, 1440])
                  ListTile(
                      title: Text(n < 0
                          ? '不提醒'
                          : n == 0
                              ? '截止时提醒'
                              : '提前 $n 分钟'),
                      trailing: (p.getInt('todo_advance') ?? 0) == n
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () async {
                        await p.setInt('todo_advance', n);
                        if (ctx.mounted) Navigator.pop(ctx);
                      })
              ]))
            ]);
          }));
}

DateTime todoDay(DateTime d) => DateTime(d.year, d.month, d.day);
Todo moveTodo(Todo t, DateTime date) {
  final day = todoDay(date);
  final delta = day.difference(todoDay(t.date));
  return t.copyWith(
      date: day,
      dueAt: t.dueAt?.add(delta),
      reminderTime: t.reminderTime?.add(delta));
}

class TodoManagerPage extends StatefulWidget {
  const TodoManagerPage({super.key});
  @override
  State<TodoManagerPage> createState() => _Manager();
}

class _Manager extends State<TodoManagerPage> {
  final repo = TodoRepository.instance;
  List<Todo> tasks = [];
  String filter = '待处理';
  final selected = <String>{};
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final all = await repo.getAll();
    if (mounted) {
      setState(() {
        tasks = all
            .where((e) =>
                !e.id.startsWith('course_') &&
                !e.isLearningWork &&
                !e.isRepeating)
            .toList()
          ..sort((a, b) => (a.dueAt ?? a.date).compareTo(b.dueAt ?? b.date));
        selected.clear();
      });
    }
  }

  Future<void> change(List<Todo> list, String action) async {
    if (busy || list.isEmpty) return;
    setState(() => busy = true);
    try {
      final today = todoDay(DateTime.now());
      DateTime? target;
      if (action == '改期') {
        target = await showDatePicker(
            context: context,
            firstDate: today,
            lastDate: DateTime(today.year + 5),
            initialDate: today);
        if (target == null) return;
      }
      if (action == '删除') {
        if (!mounted) return;
        final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
                    title: const Row(children: [
                      Expanded(child: Text('删除待办')),
                      CloseButton()
                    ]),
                    content: Text('删除选中的 ${list.length} 项待办？'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('删除'))
                    ]));
        if (ok != true) return;
      }
      final current = {for (final e in await repo.getAll()) e.compositeKey: e};
      for (final item in list) {
        final t = current[item.compositeKey];
        if (t == null) continue;
        switch (action) {
          case '完成':
          case '恢复':
            if (t.completed != (action == '完成')) await repo.toggleComplete(t);
          case '删除':
            await repo.delete(t);
          case '明天':
          case '改期':
            await repo.update(
                moveTodo(t, target ?? today.add(const Duration(days: 1))));
        }
      }
      todoChanges.value++;
      await load();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(Todo t) async {
    final v = await Navigator.push<Todo>(
        context, MaterialPageRoute(builder: (_) => _Steps(t)));
    if (v != null && mounted) {
      if (v.extraLeads.isNotEmpty || v.reminderTime != null) {
        await repo.ensureNotificationPermission();
      }
      await repo.update(v);
      todoChanges.value++;
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), day = todoDay(now);
    bool match(Todo t) => switch (filter) {
          '已归档' => t.completed,
          '昨日未完成' => !t.completed &&
              todoDay(t.date) == day.subtract(const Duration(days: 1)),
          '逾期' => !t.completed &&
              (t.dueAt ?? todoDay(t.date).add(const Duration(days: 1)))
                  .isBefore(now),
          '待处理' => !t.completed,
          _ => t.category == filter || t.tag == filter,
        };
    final rows = tasks.where(match).toList();
    final active =
        rows.where((e) => selected.contains(e.compositeKey)).toList();
    final ops = [
      if (active.any((t) => !t.completed)) '完成',
      if (active.any((t) => t.completed)) '恢复',
      '明天',
      '改期',
      '删除'
    ];
    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text('待办管理'),
            actions: [
              IconButton(
                  tooltip: '默认提醒',
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const TodoPreferencesPage())),
                  icon: const Icon(Icons.alarm)),
              FeatureTip(FeatureHelp.tasks, child: IconButton(
                  tooltip: '全选',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(() {
                        if (active.length == rows.length) {
                          selected.clear();
                        } else {
                          selected.addAll(rows.map((t) => t.compositeKey));
                        }
                      })))
            ]),
        bottomNavigationBar: active.isEmpty
            ? null
            : SafeArea(
                child: Wrap(alignment: WrapAlignment.center, children: [
                for (final a in ops)
                  TextButton(
                      onPressed: busy ? null : () => change(active, a),
                      child: Text(a))
              ])),
        body: SafeArea(
            child: Column(children: [
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final item in {
                  '待处理',
                  '昨日未完成',
                  '逾期',
                  '已归档',
                  for (final t in tasks) ...[t.category, t.tag]
                }..remove(''))
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                          label: Text(item),
                          selected: filter == item,
                          onSelected: (_) => setState(() {
                                filter = item;
                                selected.clear();
                              })))
              ])),
          if (busy) const LinearProgressIndicator(),
          Expanded(
              child: rows.isEmpty
                  ? const AppEmptyState(
                      variant: EmptyArtVariant.todo,
                      title: '没有相关待办',
                      compact: true)
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (ctx, i) {
                        final t = rows[i];
                        return Dismissible(
                            key: ValueKey(t.compositeKey),
                            background: const Align(
                                alignment: Alignment.centerLeft,
                                child: Icon(Icons.done)),
                            secondaryBackground: const Align(
                                alignment: Alignment.centerRight,
                                child: Icon(Icons.more_horiz)),
                            confirmDismiss: (d) async {
                              if (d == DismissDirection.startToEnd) {
                                await change([t], t.completed ? '恢复' : '完成');
                              } else {
                                final a = await pickAction(ctx, t.title, [
                                  panelItem('推迟到明天', Icons.next_plan_outlined,
                                      id: '明天'),
                                  panelItem('改期', Icons.edit_calendar_outlined),
                                  panelItem('删除', Icons.delete_outline_rounded)
                                ]);
                                if (a != null && mounted) await change([t], a);
                              }
                              return false;
                            },
                            child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 4, 12, 6),
                                child: SettingsCard(children: [
                                  ListTile(
                                      leading: Checkbox(
                                          value:
                                              selected.contains(t.compositeKey),
                                          onChanged: (v) => setState(() {
                                                if (v == true) {
                                                  selected.add(t.compositeKey);
                                                } else {
                                                  selected
                                                      .remove(t.compositeKey);
                                                }
                                              })),
                                      title: Text(t.title),
                                      subtitle: Text([
                                        t.dayKey,
                                        t.category,
                                        t.tag,
                                        t.linkedCourse,
                                        if (t.steps.isNotEmpty)
                                          '进度 ${t.checked.length}/${t.steps.length}'
                                      ].where((e) => e.isNotEmpty).join(' · ')),
                                      onTap: () => edit(t),
                                      trailing: IconButton(
                                          tooltip: '推迟到明天',
                                          icon: const Icon(
                                              Icons.next_plan_outlined),
                                          onPressed: busy
                                              ? null
                                              : () => change([t], '明天'))),
                                  if (t.steps.isNotEmpty)
                                    Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            18, 0, 18, 12),
                                        child: LinearProgressIndicator(
                                            value: t.checked.length /
                                                t.steps.length,
                                            borderRadius:
                                                BorderRadius.circular(8)))
                                ])));
                      }))
        ])));
  }
}

class _Steps extends StatefulWidget {
  const _Steps(this.t);
  final Todo t;
  @override
  State<_Steps> createState() => _StepEditor();
}

class _StepEditor extends State<_Steps> {
  late final t = widget.t;
  late String category = t.category,
      tag = t.tag,
      course = t.linkedCourse,
      note = t.noteId;
  late final steps = [...t.steps],
      checked = t.checked.toSet(),
      leads = t.extraLeads.toSet();
  late DateTime? alarm = t.reminderTime;
  final input = TextEditingController();
  List<String> courses = [];
  List<PocketNote> notes = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final c = await CourseStorage.loadCourses();
    final n = await NotebookStore.read();
    if (mounted) {
      setState(() {
        courses = c.map((e) => e.name).toSet().toList();
        notes = n;
      });
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void add() {
    if (input.text.trim().isNotEmpty) {
      steps.add(input.text.trim());
      input.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final linked = notes.where((e) => e.id == note).firstOrNull;
    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: Text(t.title),
            actions: [
              TextButton(
                  onPressed: () {
                    add();
                    Navigator.pop(
                        context,
                        t.copyWith(
                            category: category.trim(),
                            tag: tag.trim(),
                            linkedCourse: course,
                            noteId: note,
                            steps: steps,
                            checked: checked.toList(),
                            extraLeads: leads.toList(),
                            reminderTime: alarm,
                            clearReminder: alarm == null,
                            remindLeadMinutes: alarm == null
                                ? 0
                                : t.dueAt?.difference(alarm!).inMinutes ?? 0));
                  },
                  child: const Text('保存'))
            ]),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('子任务 · ${checked.length}/${steps.length}'),
          for (var i = 0; i < steps.length; i++)
            CheckboxListTile(
                value: checked.contains(i),
                title: Text(steps[i]),
                onChanged: (v) => setState(() {
                      if (v == true) {
                        checked.add(i);
                      } else {
                        checked.remove(i);
                      }
                    }),
                secondary: IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => setState(() {
                          steps.removeAt(i);
                          final next = checked
                              .where((n) => n != i)
                              .map((n) => n > i ? n - 1 : n)
                              .toList();
                          checked
                            ..clear()
                            ..addAll(next);
                        }))),
          TextField(
              controller: input,
              onSubmitted: (_) => setState(add),
              decoration: InputDecoration(
                  hintText: '新子任务',
                  suffixIcon: IconButton(
                      onPressed: () => setState(add),
                      icon: const Icon(Icons.add)))),
          TextFormField(
              initialValue: category,
              onChanged: (v) => category = v,
              decoration: const InputDecoration(labelText: '分类')),
          TextFormField(
              initialValue: tag,
              onChanged: (v) => tag = v,
              decoration: const InputDecoration(labelText: '标签')),
          DropdownButton<String>(
              isExpanded: true,
              value: course,
              items: [
                for (final c in {'', course, ...courses})
                  DropdownMenuItem(
                      value: c, child: Text(c.isEmpty ? '关联课程' : c))
              ],
              onChanged: (v) => setState(() => course = v!)),
          DropdownButton<String>(
              isExpanded: true,
              value: linked?.id ?? '',
              items: [
                const DropdownMenuItem(value: '', child: Text('关联笔记')),
                for (final n in notes)
                  DropdownMenuItem(value: n.id, child: Text(n.heading))
              ],
              onChanged: (v) => setState(() => note = v!)),
          if (linked != null)
            TextButton(
                onPressed: () async {
                  await openNotebookEditor(context, note: linked);
                  await load();
                },
                child: const Text('打开关联笔记')),
          ListTile(
              title: const Text('单独设置提醒时间'),
              subtitle: Text(
                  alarm == null ? '关闭' : alarm.toString().substring(0, 16)),
              trailing: IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() => alarm = null)),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                    context: context,
                    firstDate: todoDay(now),
                    lastDate: DateTime(now.year + 5));
                if (d == null || !context.mounted) return;
                final a = await showTimePicker(
                    context: context, initialTime: TimeOfDay.now());
                if (a == null || !context.mounted) return;
                final when = DateTime(d.year, d.month, d.day, a.hour, a.minute);
                if (!when.isAfter(DateTime.now())) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('请选择未来时间')));
                  return;
                }
                setState(() => alarm = when);
              }),
          if (t.dueAt != null) ...[
            const Text('额外提醒 · 截止前'),
            Wrap(spacing: 6, children: [
              for (final n in [5, 15, 30, 60, 1440])
                FilterChip(
                    label: Text(n == 1440 ? '1 天' : '$n 分钟'),
                    selected: leads.contains(n),
                    onSelected: (v) => setState(() {
                          if (v) {
                            leads.add(n);
                          } else {
                            leads.remove(n);
                          }
                        }))
            ])
          ]
        ])));
  }
}
