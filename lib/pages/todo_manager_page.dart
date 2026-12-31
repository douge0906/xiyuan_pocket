import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/todo.dart';
import '../repositories/todo_repository.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../services/notebook_store.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/action_panel.dart';
import '../widgets/app_card.dart';
import '../widgets/campus_card_header.dart';
import '../widgets/deer_art.dart';
import '../widgets/empty_state_art.dart';
import '../widgets/feature_tip.dart';
import '../widgets/settings_rows.dart';
import '../widgets/state_views.dart';
import '../widgets/style_chrome.dart';
import '../widgets/managed_task_card.dart';
import '../widgets/task_confirmation.dart';
import 'add_todo_dialog.dart';
import 'date_pick_dialog.dart';
import 'study_links.dart';
import 'tools/notebook_page.dart';

class TodoPreferencesPage extends StatefulWidget {
  const TodoPreferencesPage({super.key});
  @override
  State<TodoPreferencesPage> createState() => _TodoPreferences();
}

class _TodoPreferences extends State<TodoPreferencesPage> {
  late final _prefs = SharedPreferences.getInstance();
  bool _saving = false;

  Future<void> _save(SharedPreferences prefs, int minutes) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (await prefs.setInt('todo_advance', minutes)) {
        if (mounted) Navigator.pop(context);
        return;
      }
    } catch (_) {
      // 保持页面开启，允许用户重试。
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.tr('保存失败，请重试'))));
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving,
      child: StyledPageScaffold(
          safeBottom: true,
          appBar: AppBar(
              backgroundColor: context.styledBarColor,
              scrolledUnderElevation: 0,
              centerTitle: true,
              title: FittedBox(
                  fit: BoxFit.scaleDown, child: Text(S.tr('默认待办提醒')))),
          body: FutureBuilder<SharedPreferences>(
              future: _prefs,
              builder: (ctx, s) {
                if (s.hasError) return Center(child: Text(S.tr('无法读取待办')));
                final p = s.data;
                if (p == null) return const LoadingState();
                final selected = p.getInt('todo_advance') ?? 0;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                      child: Text(S.tr('新增待办时默认使用，可在每条待办中单独修改。'),
                          style: TextStyle(
                              color: context.textSecondary,
                              fontSize: AppTheme.fontBody,
                              height: 1.55))),
                  SettingsCard(
                      children: settingsWithDividers(context, [
                    for (final minutes in {...todoReminderOptions, selected})
                      ListTile(
                          key: ValueKey('task-default-$minutes'),
                          title: Text(todoReminderLabel(minutes)),
                          selected: minutes == selected,
                          selectedColor: context.actionColor,
                          trailing: minutes == selected
                              ? const Icon(Icons.check_circle_rounded)
                              : null,
                          onTap: _saving ? null : () => _save(p, minutes)),
                  ]))
                ]);
              })));
}

DateTime todoDay(DateTime d) => DateTime(d.year, d.month, d.day);
Todo moveTodo(Todo t, DateTime date) {
  final day = todoDay(date);
  final delta = day.difference(todoDay(t.date));
  return t.copyWith(
      date: day,
      completedDay: t.completedDayAfterMove(day),
      dueAt: t.dueAt?.add(delta),
      reminderTime: t.reminderTime?.add(delta));
}

enum _Filter {
  pending('待处理'),
  yesterday('昨日未完成'),
  overdue('逾期'),
  archived('已归档');

  const _Filter(this.key);
  final String key;
}

enum _Op {
  complete('完成', Icons.done_rounded),
  restore('恢复', Icons.undo_rounded),
  tomorrow('明天', Icons.next_plan_outlined),
  move('改期', Icons.edit_calendar_outlined),
  delete('删除', Icons.delete_outline_rounded);

  const _Op(this.key, this.icon);
  final String key;
  final IconData icon;
}

bool _overdue(Todo task, DateTime now) =>
    !task.completed &&
    (task.dueAt?.isBefore(now) ??
        DateUtils.dateOnly(task.date).isBefore(DateUtils.dateOnly(now)));

class TodoManagerPage extends StatefulWidget {
  const TodoManagerPage({super.key});
  @override
  State<TodoManagerPage> createState() => _Manager();
}

class _Manager extends State<TodoManagerPage> {
  final _repo = TodoRepository.instance;
  final _selected = <String>{};
  final _scroll = ScrollController();
  final _chips = ScrollController();
  List<Todo> _tasks = [];
  Set<String> _labels = {};
  _Filter _filter = _Filter.pending;
  String? _label;
  bool _busy = false, _loading = true, _failed = false;
  int _request = 0;
  int get _account => StorageService.accountRevision.value;
  bool _current(int account) => mounted && account == _account;

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_reset);
    todoChanges.addListener(_onChange);
    _load();
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_reset);
    todoChanges.removeListener(_onChange);
    _scroll.dispose();
    _chips.dispose();
    super.dispose();
  }

  void _onChange() {
    if (!_busy) _load();
  }

  void _reset() {
    setState(() {
      _loading = true;
      _failed = _busy = false;
      _tasks = [];
      _labels = {};
      _filter = _Filter.pending;
      _label = null;
      _selected.clear();
    });
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final all = await _repo.getAll();
      if (!mounted || request != _request) return;
      final list = all.where((t) => t.isManualOneOff).toList()
        ..sort((a, b) {
          final byDay =
              DateUtils.dateOnly(a.date).compareTo(DateUtils.dateOnly(b.date));
          if (byDay != 0) return byDay;
          final dueA = a.dueAt, dueB = b.dueAt;
          if (dueA == null && dueB != null) return 1;
          if (dueB == null && dueA != null) return -1;
          final byDue = dueA != null && dueB != null ? dueA.compareTo(dueB) : 0;
          return byDue != 0 ? byDue : a.compositeKey.compareTo(b.compositeKey);
        });
      setState(() {
        _tasks = list;
        _labels = {
          for (final t in list) ...[t.category, t.tag]
        }..remove('');
        if (_label != null && !_labels.contains(_label)) {
          _label = null;
          if (_chips.hasClients) _chips.jumpTo(0);
          if (_scroll.hasClients) _scroll.jumpTo(0);
        }
        _loading = _failed = false;
        _selected.clear();
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
        _selected.clear();
      });
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _apply(
      int account, List<Todo> tasks, Todo? Function(Todo) change,
      {bool permission = false}) async {
    if (!_current(account) || _busy || tasks.isEmpty) return;
    setState(() => _busy = true);
    try {
      final granted = !permission || await _repo.ensureNotificationPermission();
      if (!_current(account)) return;
      final saved = await _repo.editManual(tasks, change,
          isCurrent: () => _current(account));
      if (!_current(account)) return;
      if (saved) todoChanges.value++;
      await _load();
      if (!_current(account)) return;
      if (!saved) {
        _notice(S.tr('待办已变化，已重新加载，请核对后再试'));
      } else if (!granted) {
        _notice(S.tr('提醒已保存，但通知权限未开启 —— 到系统设置里允许通知才会响'));
      }
    } catch (_) {
      if (!_current(account)) return;
      todoChanges.value++;
      await _load();
      if (_current(account)) _notice(S.tr('未能完成操作，请核对清单后重试'));
    } finally {
      if (_current(account)) setState(() => _busy = false);
    }
  }

  Future<void> _change(List<Todo> tasks, _Op op) async {
    if (_busy || tasks.isEmpty) return;
    final account = _account;
    final today = todoDay(DateTime.now());
    final tomorrow = DateUtils.addDaysToDate(today, 1);
    DateTime? picked;
    if (op == _Op.move) {
      picked = await pickTaskDate(context,
          initial: tasks.length == 1 ? tasks.single.date : today);
      if (picked == null || !_current(account)) return;
    } else if (op == _Op.delete) {
      final confirmed = await confirmTaskAction(
          context,
          S.tr('删除待办'),
          tasks.length == 1
              ? S.trArgs('删除「{name}」？', {'name': tasks.single.title})
              : S.trArgs('删除选中的 {n} 项待办？', {'n': tasks.length}),
          S.tr('删除'));
      if (!confirmed || !_current(account)) return;
    }
    await _apply(
        account,
        tasks,
        (t) => switch (op) {
              _Op.complete => t.completed
                  ? t
                  : t.copyWith(completed: true, completedDay: t.dayKey),
              _Op.restore => !t.completed
                  ? t
                  : t.copyWith(completed: false, clearCompletedDay: true),
              _Op.delete => null,
              _Op.tomorrow || _Op.move => moveTodo(t, picked ?? tomorrow),
            });
  }

  Future<void> _more(Todo task) async {
    final account = _account;
    final key = await pickAction(context, task.title, [
      for (final op in [
        task.completed ? _Op.restore : _Op.complete,
        _Op.tomorrow,
        _Op.move,
        _Op.delete
      ])
        panelItem(S.tr(op == _Op.tomorrow ? '推迟到明天' : op.key), op.icon,
            id: op.name),
    ]);
    if (key != null && _current(account)) {
      await _change([task], _Op.values.byName(key));
    }
  }

  Future<void> _edit(Todo task) async {
    final account = _account;
    final value = await Navigator.push<Todo>(
        context, MaterialPageRoute(builder: (_) => _Steps(task)));
    if (value == null || !_current(account)) return;
    await _apply(account, [task], (_) => value,
        permission: value.extraLeads.isNotEmpty || value.reminderTime != null);
  }

  void _selectFilter(_Filter filter, [String? label]) {
    setState(() {
      _filter = filter;
      _label = label;
      _selected.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (label == null && filter == _Filter.pending && _chips.hasClients) {
      _chips.jumpTo(0);
    }
  }

  bool _match(Todo t, DateTime now, DateTime yesterday) {
    if (_label != null) return t.category == _label || t.tag == _label;
    return switch (_filter) {
      _Filter.pending => !t.completed,
      _Filter.yesterday =>
        !t.completed && DateUtils.isSameDay(t.date, yesterday),
      _Filter.overdue => _overdue(t, now),
      _Filter.archived => t.completed,
    };
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final yesterday = DateUtils.addDaysToDate(now, -1);
    final rows = _tasks.where((t) => _match(t, now, yesterday)).toList();
    final active =
        rows.where((e) => _selected.contains(e.compositeKey)).toList();
    final selecting = active.isNotEmpty;
    final allSelected = selecting && active.length == rows.length;

    return PopScope(
        canPop: !_busy && !selecting,
        onPopInvokedWithResult: (done, _) {
          if (!done && !_busy) setState(_selected.clear);
        },
        child: StyledPageScaffold(
          safeBottom: true,
          appBar: AppBar(
              backgroundColor: context.styledBarColor,
              scrolledUnderElevation: 0,
              centerTitle: true,
              leading: selecting
                  ? IconButton(
                      tooltip: S.tr('结束多选'),
                      onPressed: _busy ? null : () => setState(_selected.clear),
                      icon: const Icon(Icons.close_rounded))
                  : null,
              title: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                      selecting
                          ? S.trArgs('已选 {n} 项', {'n': active.length})
                          : S.tr('待办管理'),
                      style: TextStyle(
                          color: context.textPrimary,
                          fontSize: AppTheme.fontTitle,
                          fontWeight: FontWeight.bold))),
              actions: [
                if (!selecting)
                  IconButton(
                      tooltip: S.tr('默认提醒'),
                      icon: const Icon(Icons.alarm_rounded),
                      onPressed: _busy
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const TodoPreferencesPage()))),
                FeatureTip(FeatureHelp.tasks,
                    child: IconButton(
                        tooltip: S.tr(allSelected ? '取消全选' : '全选'),
                        icon: Icon(allSelected
                            ? Icons.deselect_rounded
                            : Icons.select_all_rounded),
                        onPressed: _busy || _failed || rows.isEmpty
                            ? null
                            : () => setState(() {
                                  _selected.clear();
                                  if (!allSelected) {
                                    _selected.addAll(
                                        rows.map((t) => t.compositeKey));
                                  }
                                })))
              ]),
          bottomNavigationBar: selecting ? _batchBar(active) : null,
          body: _body(rows, now, selecting),
        ));
  }

  Widget _body(List<Todo> rows, DateTime now, bool selecting) {
    if (_loading) return const LoadingState();
    if (_failed) {
      return ListView(children: [
        AppEmptyState(
            variant: EmptyArtVariant.todo,
            title: S.tr('无法读取待办'),
            actionLabel: S.tr('重试'),
            onAction: _reset)
      ]);
    }
    final filters = _tasks.isNotEmpty;
    final banner = context.tokens.isAiry &&
        rows.isNotEmpty &&
        MediaQuery.sizeOf(context).height > 410;
    final list = CustomScrollView(controller: _scroll, slivers: [
      if (banner) SliverToBoxAdapter(child: _summary(now, rows)),
      if (filters) SliverToBoxAdapter(child: _filters()),
      if (rows.isEmpty)
        SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
                child: AppEmptyState(
              variant: EmptyArtVariant.todo,
              title: S.tr(filters ? '没有相关待办' : '还没有单次待办'),
              subtitle: filters ? null : S.tr('回到日历可添加单次待办'),
              actionLabel: _filter != _Filter.pending ? S.tr('查看待处理') : null,
              onAction: _filter != _Filter.pending
                  ? () => _selectFilter(_Filter.pending)
                  : null,
            )))
      else
        SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
            sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (_, index) => _card(rows[index], now, selecting)))
    ]);
    return Column(children: [
      if (_busy) const LinearProgressIndicator(),
      Expanded(child: AbsorbPointer(absorbing: _busy, child: list))
    ]);
  }

  Widget _card(Todo task, DateTime now, bool selecting) {
    final key = task.compositeKey;
    return ManagedTaskCard(
      key: ValueKey(key),
      task: task,
      now: now,
      selected: _selected.contains(key),
      overdue: _overdue(task, now),
      selecting: selecting,
      onSelect: () => setState(() {
        if (!_selected.remove(key)) {
          _selected.add(key);
        }
      }),
      onEdit: () => _edit(task),
      onMore: () => _more(task),
      onTomorrow: () => _change([task], _Op.tomorrow),
      onComplete: () =>
          _change([task], task.completed ? _Op.restore : _Op.complete),
    );
  }

  Widget _summary(DateTime now, List<Todo> rows) {
    final pending = rows.where((e) => !e.completed).length;
    final lateCount = rows.where((t) => _overdue(t, now)).length;
    final firstLine = _label ?? S.tr('单次待办');
    final primary = _filter == _Filter.archived
        ? S.trArgs('已归档 {n} 项', {'n': rows.length})
        : pending == 0
            ? S.tr('已全部完成')
            : S.trArgs('待处理 {n} 项', {'n': pending});
    final secondary = _filter == _Filter.archived
        ? S.tr('已全部完成')
        : lateCount > 0
            ? S.trArgs('已逾期 {n} 项', {'n': lateCount})
            : S.trArgs('已归档 {n} 项', {
                'n': _label == null
                    ? _tasks.length - pending
                    : rows.length - pending
              });
    return AppCard(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 8),
        clipBehavior: Clip.antiAlias,
        radius: AppTheme.radiusLg,
        child: CampusCardHeader(
            scene: CampusScene.tasks,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(firstLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: context.actionColor,
                      fontWeight: FontWeight.w600,
                      fontSize: AppTheme.fontSmall)),
              const SizedBox(height: 5),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(primary,
                      style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: AppTheme.fontHeading))),
              const SizedBox(height: 5),
              Text(secondary,
                  style: TextStyle(
                      color: context.textSecondary,
                      fontSize: AppTheme.fontSmall)),
            ])));
  }

  Widget _filters() {
    Widget choice(_Filter filter, [String? label]) {
      final current = _filter == filter && _label == label;
      final title = label == null ? S.tr(filter.key) : '＃$label';
      return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            key: ValueKey(label == null
                ? 'task-status-${filter.name}'
                : 'task-label-$label'),
            label: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .68),
                child:
                    Text(title, overflow: TextOverflow.ellipsis, maxLines: 1)),
            selected: current,
            showCheckmark: false,
            tooltip: title,
            onSelected: (_) => _selectFilter(filter, label),
          ));
    }

    return SingleChildScrollView(
        controller: _chips,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          for (final f in _Filter.values) choice(f),
          for (final label in _labels) choice(_Filter.pending, label),
        ]));
  }

  Widget _batchBar(List<Todo> active) {
    final ops = [
      if (active.any((t) => !t.completed)) _Op.complete,
      if (active.any((t) => t.completed)) _Op.restore,
      _Op.tomorrow,
      _Op.move,
      _Op.delete
    ];
    return Material(
        color: context.cardColor,
        child: SafeArea(
            top: false,
            child: LayoutBuilder(builder: (context, box) {
              final compact = box.maxHeight < 400 ||
                  MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall) >
                      17;
              return Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                  child: Row(children: [
                    for (final op in ops)
                      Expanded(
                          child: Tooltip(
                              message:
                                  S.tr(op == _Op.tomorrow ? '推迟到明天' : op.key),
                              child: TextButton(
                                  key: ValueKey('task-batch-${op.name}'),
                                  style: TextButton.styleFrom(
                                      foregroundColor: op == _Op.delete
                                          ? context.dangerColor
                                          : context.actionColor,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4, horizontal: 2),
                                      minimumSize: const Size(0, 48)),
                                  onPressed:
                                      _busy ? null : () => _change(active, op),
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(op.icon, size: 21),
                                        if (!compact) ...[
                                          const SizedBox(height: 2),
                                          FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(S.tr(op.key),
                                                  style: const TextStyle(
                                                      fontSize:
                                                          AppTheme.fontSmall)))
                                        ]
                                      ]))))
                  ]));
            })));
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
