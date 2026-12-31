import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../services/notebook_store.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/course_time_picker.dart';
import '../widgets/entry_dialog.dart';
import '../widgets/style_chrome.dart';
import '../widgets/task_confirmation.dart';
import 'date_pick_dialog.dart';
import 'tools/notebook_page.dart';

/// 附加信息编辑器。主标题和日期沿用原待办，由管理页核对快照后保存。
class TodoDetailsPage extends StatefulWidget {
  const TodoDetailsPage({super.key, required this.task, required this.onSave});
  final Todo task;
  final Future<bool> Function(Todo task) onSave;
  @override
  State<TodoDetailsPage> createState() => _Details();
}

class _Details extends State<TodoDetailsPage> {
  late final _task = widget.task;
  late final _account = StorageService.accountRevision.value;
  late final _category = TextEditingController(text: _task.category);
  late final _tag = TextEditingController(text: _task.tag);
  final _input = TextEditingController();
  late final _steps = [..._task.steps];
  late final _checked =
      _task.checked.where((i) => i >= 0 && i < _steps.length).toSet();
  late final _leads = _task.extraLeads.toSet();
  late String _course = _task.linkedCourse, _note = _task.noteId;
  late DateTime? _alarm = _task.reminderTime;
  List<String> _courses = [];
  Map<String, PocketNote> _notes = {};
  bool _saving = false, _confirming = false, _linkError = false;
  int _loadId = 0;
  bool get _current =>
      mounted && _account == StorageService.accountRevision.value;
  bool get _dirty =>
      _input.text.trim().isNotEmpty ||
      _category.text.trim() != _task.category ||
      _tag.text.trim() != _task.tag ||
      _course != _task.linkedCourse ||
      _note != _task.noteId ||
      _alarm != _task.reminderTime ||
      !listEquals(_steps, _task.steps) ||
      !setEquals(_checked, _task.checked.toSet()) ||
      !setEquals(_leads, _task.extraLeads.toSet());

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_onAccount);
    _load();
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_onAccount);
    _category.dispose();
    _tag.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onAccount() {
    FocusScope.of(context).unfocus();
    setState(() {
      _courses = [];
      _notes = {};
    });
  }

  Future<void> _load() async {
    if (!_current) return;
    final id = ++_loadId;
    var failed = false;
    var courses = <String>[];
    var notes = <String, PocketNote>{};
    try {
      courses = (await CourseStorage.loadCourses())
          .map((c) => c.name)
          .toSet()
          .toList();
    } catch (_) {
      failed = true;
    }
    if (!_current || id != _loadId) return;
    try {
      notes = {
        for (final n in await NotebookStore.read())
          if (n.id.isNotEmpty) n.id: n
      };
    } catch (_) {
      failed = true;
    }
    if (!_current || id != _loadId) return;
    setState(() {
      _courses = courses;
      _notes = notes;
      _linkError = failed;
    });
  }

  void _add() {
    final content = _input.text.trim();
    if (content.isEmpty) return;
    _steps.add(content);
    _input.clear();
  }

  void _remove(int i) {
    _steps.removeAt(i);
    final updated =
        _checked.where((n) => n != i).map((n) => n > i ? n - 1 : n).toSet();
    _checked
      ..clear()
      ..addAll(updated);
  }

  Future<void> _save() async {
    if (!_current || _saving || _confirming) return;
    FocusScope.of(context).unfocus();
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _add();
      _saving = true;
    });
    final updated = _task.copyWith(
        category: _category.text.trim(),
        tag: _tag.text.trim(),
        linkedCourse: _course,
        noteId: _note,
        steps: List.of(_steps),
        checked: _checked.toList()..sort(),
        extraLeads: _leads.toList()..sort(),
        reminderTime: _alarm,
        clearReminder: _alarm == null,
        remindLeadMinutes: _alarm == _task.reminderTime
            ? _task.remindLeadMinutes
            : _alarm == null
                ? 0
                : _task.dueAt?.difference(_alarm!).inMinutes ?? 0);
    try {
      if (await widget.onSave(updated) && mounted && _current) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (_current) _notice('保存失败，请重试');
    } finally {
      if (_current) setState(() => _saving = false);
    }
  }

  void _notice(String label) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(S.tr(label))));
  }

  Future<void> _confirmLeave() async {
    if (_saving || _confirming || !_current) return;
    _confirming = true;
    FocusScope.of(context).unfocus();
    try {
      final discard = await confirmTaskAction(
          context, S.tr('放弃更改？'), S.tr('更改尚未保存，离开后将丢失。'), S.tr('放弃更改'));
      if (discard && mounted && _current) Navigator.pop(context);
    } finally {
      _confirming = false;
    }
  }

  Future<void> _pickAlarm() async {
    FocusScope.of(context).unfocus();
    final initial = _alarm ?? _task.dueAt ?? DateTime.now();
    final day = await pickTaskDate(context, initial: initial);
    if (!mounted || day == null || !_current) return;
    final time = await showCourseTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null || !_current) return;
    final when = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!when.isAfter(DateTime.now())) {
      _notice('请选择未来时间');
      return;
    }
    setState(() => _alarm = when);
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return StyledPageScaffold(
          appBar: AppBar(), body: Center(child: Text(S.tr('账号已切换，请重新打开待办'))));
    }
    return PopScope(
        canPop: !_saving && !_dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        child: StyledPageScaffold(
          safeBottom: true,
          appBar: AppBar(
            backgroundColor: context.styledBarColor,
            centerTitle: true,
            scrolledUnderElevation: 0,
            title: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(S.tr('待办详情'),
                    style: TextStyle(
                        color: context.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: AppTheme.fontTitle))),
            actions: [
              TextButton(
                  key: const ValueKey('details-save'),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(S.tr('保存'),
                          style: TextStyle(
                              color: context.actionColor,
                              fontSize: AppTheme.fontBody,
                              fontWeight: FontWeight.w600)))
            ],
          ),
          body: AbsorbPointer(
              absorbing: _saving,
              child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  children: [
                    Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_task.title,
                                  style: TextStyle(
                                      fontSize: AppTheme.fontHeading,
                                      fontWeight: FontWeight.bold,
                                      color: context.textPrimary)),
                              const SizedBox(height: 4),
                              Text(
                                  [
                                    if (_task.completed) S.tr('已归档'),
                                    _task.dueAt == null
                                        ? _task.dayKey
                                        : _stamp(_task.dueAt!)
                                  ].join(' · '),
                                  style: TextStyle(
                                      color: context.textSecondary,
                                      fontSize: AppTheme.fontSmall)),
                            ])),
                    _stepsCard(),
                    _linksCard(),
                    _remindersCard(),
                  ])),
        ));
  }

  String _stamp(DateTime d) =>
      '${Todo.dayKeyOf(d)}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _section(IconData icon, String label, List<Widget> children,
          {String? trailing}) =>
      AppCard(
          radius: AppTheme.radiusLg,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          margin: const EdgeInsets.only(bottom: 12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: context.actionColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(S.tr(label),
                      style: TextStyle(
                          color: context.textPrimary,
                          fontSize: AppTheme.fontTitle,
                          fontWeight: FontWeight.bold))),
              if (trailing != null)
                Text(trailing,
                    style: TextStyle(
                        color: context.actionColor,
                        fontWeight: FontWeight.w600,
                        fontSize: AppTheme.fontBody)),
            ]),
            const SizedBox(height: 12),
            ...children
          ]));

  Widget _stepsCard() => _section(
      Icons.checklist_rounded,
      '子任务',
      [
        if (_steps.isNotEmpty) ...[
          LinearProgressIndicator(
              value: _checked.length / _steps.length,
              color: context.actionColor,
              backgroundColor: context.actionColor.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 4),
        ],
        for (var i = 0; i < _steps.length; i++) _step(i),
        if (_steps.isNotEmpty) const SizedBox(height: 6),
        TextField(
          key: const ValueKey('details-step-input'),
          controller: _input,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => setState(_add),
          decoration: EntryDialog.field(context, S.tr('新子任务')).copyWith(
              suffixIcon: IconButton(
                  onPressed: () => setState(_add),
                  icon: Icon(Icons.add_rounded, color: context.actionColor),
                  tooltip: S.tr('添加子任务'))),
        )
      ],
      trailing: '${_checked.length}/${_steps.length}');

  Widget _step(int index) {
    final checked = _checked.contains(index);
    return Row(children: [
      Expanded(
          child: CheckboxListTile(
              key: ValueKey('details-step-$index'),
              value: checked,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_steps[index],
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      decoration: checked ? TextDecoration.lineThrough : null,
                      color: checked
                          ? context.textSecondary
                          : context.textPrimary)),
              onChanged: (value) => setState(() {
                    if (value == true) {
                      _checked.add(index);
                    } else {
                      _checked.remove(index);
                    }
                  }))),
      IconButton(
          onPressed: () => setState(() => _remove(index)),
          tooltip: S.tr('移除子任务'),
          icon: Icon(Icons.remove_circle_outline_rounded,
              color: context.textSecondary, size: 19))
    ]);
  }

  Widget _linksCard() {
    final linked = _notes[_note];
    final compact = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final category = _field('分类', _category);
    final tag = _field('标签', _tag);
    return _section(Icons.link_rounded, '分类与关联', [
      if (compact) ...[category, const SizedBox(height: 12), tag] else
        Row(children: [
          Expanded(child: category),
          const SizedBox(width: 10),
          Expanded(child: tag)
        ]),
      const SizedBox(height: 6),
      _choice(
          'course',
          Icons.menu_book_outlined,
          _course,
          {
            '': S.tr('关联课程'),
            for (final name in {..._courses, _course})
              if (name.isNotEmpty) name: name,
          },
          (v) => _course = v),
      _choice(
          'note',
          Icons.sticky_note_2_outlined,
          _note,
          {
            '': S.tr('关联笔记'),
            if (_note.isNotEmpty && linked == null) _note: S.tr('原笔记暂不可用'),
            for (final n in _notes.values)
              n.id: n.heading.trim().isEmpty ? S.tr('无标题笔记') : n.heading,
          },
          (v) => _note = v),
      if (linked != null)
        TextButton(
            onPressed: () async {
              FocusScope.of(context).unfocus();
              await openNotebookEditor(context, note: linked);
              if (_current) await _load();
            },
            child: Text(S.tr('打开关联笔记'))),
      if (_linkError)
        TextButton(
            onPressed: _load,
            child: Text('${S.tr('部分关联内容暂不可用')}  ${S.tr('重试')}')),
    ]);
  }

  Widget _field(String title, TextEditingController controller) => TextField(
      controller: controller,
      textInputAction: TextInputAction.next,
      onChanged: (_) => setState(() {}),
      decoration: EntryDialog.field(context, S.tr(title))
          .copyWith(labelText: S.tr(title), hintText: ''));

  Widget _choice(String id, IconData icon, String value,
          Map<String, String> options, ValueChanged<String> onChanged) =>
      Row(children: [
        Icon(icon, size: 18, color: context.textSecondary),
        const SizedBox(width: 12),
        Expanded(
            child: DropdownButton<String>(
                key: ValueKey('details-$id'),
                value: value,
                isExpanded: true,
                itemHeight: null,
                borderRadius: AppTheme.radiusMdAll,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: AppTheme.fontBody, color: context.textPrimary),
                items: [
                  for (final entry in options.entries)
                    DropdownMenuItem(
                        value: entry.key,
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(entry.value,
                                maxLines: 2, overflow: TextOverflow.ellipsis)))
                ],
                onChanged: (v) {
                  if (v != null) setState(() => onChanged(v));
                })),
      ]);

  Widget _remindersCard() => _section(Icons.notifications_none_rounded, '提醒', [
        Row(children: [
          Expanded(
              child: InkWell(
                  key: const ValueKey('details-alarm'),
                  onTap: _pickAlarm,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(S.tr('单独设置提醒时间'),
                                style: TextStyle(
                                    color: context.textPrimary,
                                    fontSize: AppTheme.fontBody)),
                            const SizedBox(height: 3),
                            Text(
                                _alarm == null ? S.tr('尚未设置') : _stamp(_alarm!),
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    color: _alarm == null
                                        ? context.textSecondary
                                        : context.actionColor)),
                          ])))),
          if (_alarm != null)
            IconButton(
                tooltip: S.tr('清除提醒'),
                onPressed: () => setState(() => _alarm = null),
                icon: Icon(Icons.close_rounded,
                    color: context.textSecondary, size: 20))
          else
            IconButton(
                tooltip: S.tr('选择时间'),
                onPressed: _pickAlarm,
                icon: Icon(Icons.chevron_right_rounded,
                    color: context.textSecondary))
        ]),
        if (_task.dueAt != null) ...[
          Divider(color: context.borderColor, height: 22),
          Text(S.tr('额外提醒 · 截止前'),
              style: TextStyle(
                  color: context.textSecondary, fontSize: AppTheme.fontSmall)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, children: [
            for (final minutes in {5, 15, 30, 60, 1440, ..._leads})
              FilterChip(
                  key: ValueKey('details-lead-$minutes'),
                  label: Text(switch (minutes) {
                    60 => S.tr('1 小时'),
                    1440 => S.tr('1 天'),
                    _ => S.trArgs('{n} 分钟', {'n': minutes})
                  }),
                  selected: _leads.contains(minutes),
                  onSelected: (v) => setState(() {
                        if (v) {
                          _leads.add(minutes);
                        } else {
                          _leads.remove(minutes);
                        }
                      }))
          ])
        ]
      ]);
}
