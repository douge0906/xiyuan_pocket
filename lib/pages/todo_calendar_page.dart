import 'todo_manager_page.dart';
import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../services/study_agenda.dart';
import '../services/storage_service.dart';
import '../widgets/deer_art.dart';
import '../widgets/campus_card_header.dart';
import 'study_links.dart';
import '../services/app_locale.dart';
import '../services/chaoxing/chaoxing_sync_service.dart';
import '../widgets/empty_state_art.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/state_views.dart';
import '../widgets/style_chrome.dart';

/// 待办日历按天汇总未完成项和课程，点选日期只查看，不会触发改期或完成。
class TodoCalendarPage extends StatefulWidget {
  const TodoCalendarPage(
      {super.key, this.initialDate, this.loadAgenda = StudyAgenda.loadTasks});
  final Future<StudyAgenda> Function() loadAgenda;
  final DateTime? initialDate;

  static Future<void> open(BuildContext context, {DateTime? date}) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, __, ___) => TodoCalendarPage(initialDate: date),
        transitionsBuilder: (context, animation, secondary, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(opacity: curved, child: child),
          );
        },
      ),
    );
  }

  @override
  State<TodoCalendarPage> createState() => _TodoCalendarPageState();
}

class _TodoCalendarPageState extends State<TodoCalendarPage>
    with WidgetsBindingObserver {
  static const _shortWeekEn = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static const _weekCn = ['一', '二', '三', '四', '五', '六', '日'];

  /// 红色由浅到深四档（0 件不着色）。
  static const List<Color> _heat = [
    Color(0x00FFFFFF), // 0
    Color(0xFFFDEDED), // 1
    Color(0xFFF8CFCF), // 2
    Color(0xFFEFA9A9), // 3
    Color(0xFFDB7070), // 4+
  ];

  late DateTime _selected;
  late int _preferredDay;
  StudyAgenda? _agenda;
  int _request = 0;
  bool _creating = false;
  final _counts = <int, ({int pending, int courses})>{};

  DateTime get _month => DateTime(_selected.year, _selected.month);
  Color get _faint => context.textTertiary;
  Color get _text => context.textPrimary;

  @override
  void initState() {
    super.initState();
    _selected = DateUtils.dateOnly(widget.initialDate ?? DateTime.now());
    _preferredDay = _selected.day;
    WidgetsBinding.instance.addObserver(this);
    ChaoxingSyncService.revision.addListener(_load);
    StorageService.accountRevision.addListener(_onAccountChanged);
    todoChanges.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ChaoxingSyncService.revision.removeListener(_load);
    StorageService.accountRevision.removeListener(_onAccountChanged);
    todoChanges.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  void _onAccountChanged() {
    setState(() {
      _agenda = null;
      _counts.clear();
    });
    _load();
  }

  Future<void> _load() async {
    final current = ++_request;
    final agenda = await widget.loadAgenda();
    if (!mounted || current != _request) return;
    setState(() {
      _agenda = agenda;
      _countMonth();
    });
  }

  // 同月点选只读取当日详情，不再为每一次点击重算 31 天的重复任务。
  void _countMonth() {
    _counts.clear();
    final agenda = _agenda;
    if (agenda == null) return;
    final now = DateTime.now();
    final last = DateUtils.getDaysInMonth(_selected.year, _selected.month);
    for (var i = 1; i <= last; i++) {
      final d = DateTime(_selected.year, _selected.month, i);
      final pending = agenda.todos
          .where((task) => task.occursOn(d, now: now) && !task.isDoneOn(d))
          .length;
      _counts[i] = (pending: pending, courses: agenda.lessonsOn(d).length);
    }
  }

  void _select(DateTime day, {bool keepDay = false}) {
    final changed = !DateUtils.isSameMonth(_selected, day);
    setState(() {
      _selected = DateUtils.dateOnly(day);
      if (!keepDay) _preferredDay = day.day;
      if (changed) _countMonth();
    });
  }

  void _shiftMonth(int delta) {
    final month = DateTime(_selected.year, _selected.month + delta);
    final last = DateUtils.getDaysInMonth(month.year, month.month);
    _select(
        DateTime(month.year, month.month,
            _preferredDay > last ? last : _preferredDay),
        keepDay: true);
  }

  String _label(DateTime day) => S.trArgs('{m} 月 {d} 日 · 周{wd}', {
        'm': day.month,
        'd': day.day,
        'wd': S.tr(_weekCn[day.weekday - 1]),
      });

  Future<void> _add() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      await openTodoDraft(context,
          date: _selected, onSaved: (day) => _select(day));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(S.tr('保存待办失败，请重试'))));
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agenda = _agenda;
    final compact = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    return StyledPageScaffold(
      safeBottom: true,
      appBar: AppBar(
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          title: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(S.tr('待办日历'),
                  style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.bold,
                      color: _text))),
          iconTheme: IconThemeData(color: _text),
          actions: [
            IconButton(
              icon: const Icon(Icons.checklist_rounded),
              tooltip: S.tr('待办管理'),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => const TodoManagerPage())),
            ),
            if (compact)
              IconButton(
                  tooltip: S.tr('今天'),
                  onPressed: () => _select(DateTime.now()),
                  icon: const Icon(Icons.today_outlined))
            else
              TextButton(
                  onPressed: () => _select(DateTime.now()),
                  child: Text(S.tr('今天'),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.actionColor))),
          ]),
      body: agenda == null ? const LoadingState() : _content(agenda),
    );
  }

  Widget _content(StudyAgenda agenda) {
    final tasks = agenda.todos.where((t) => t.occursOn(_selected)).toList()
      ..sort((a, b) => a.compareTimeOn(b, _selected));
    final courses = agenda.lessonsOn(_selected);
    final pending = tasks.where((t) => !t.isDoneOn(_selected)).length;
    final airy = context.tokens.isAiry;
    final date = _selected;
    final dayInfo = [
      if (!agenda.unavailable.contains('待办') && tasks.isNotEmpty)
        S.trArgs('已完成 {done}/{n}',
            {'done': tasks.length - pending, 'n': tasks.length}),
      if (!agenda.unavailable.contains('课表'))
        S.trArgs('{n} 节课', {'n': courses.length}),
    ];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        children: [
          if (agenda.unavailable.isNotEmpty) ...[
            TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: Text('${S.trArgs('未能读取{source}', {
                      'source': agenda.unavailable.map(S.tr).join(' · ')
                    })} · ${S.tr('重新加载')}')),
            const SizedBox(height: 8),
          ],
          if (airy && !agenda.unavailable.contains('待办')) ...[
            _summary(pending, tasks.length, dayInfo.join(' · ')),
            const SizedBox(height: 12),
          ],
          _calendar(),
          const SizedBox(height: 12),
          AppCard(
            radius: context.designStyle.isClassic ? 16 : AppTheme.radiusLg,
            bordered: true,
            patchIndex: 1,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(_label(date),
                            key: const ValueKey('todo-selected-date'),
                            style: TextStyle(
                                fontSize: AppTheme.fontBody,
                                fontWeight: FontWeight.w600,
                                color: _text)),
                        TextButton.icon(
                            onPressed: _creating ? null : _add,
                            icon: const Icon(Icons.add_rounded, size: 19),
                            label: Text(S.tr('添加待办'))),
                      ]),
                  if (!airy && agenda.unavailable.isEmpty)
                    Text(
                        S.trArgs('{n} 条待办 · {c} 节课',
                            {'n': tasks.length, 'c': courses.length}),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall, color: _faint)),
                  if (courses.isNotEmpty) ...[
                    Text(
                        S.trArgs('课程：{names}',
                            {'names': courses.map((c) => c.name).join(' · ')}),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            height: 1.5,
                            color: context.infoColor)),
                    const SizedBox(height: 6),
                  ],
                  if (!agenda.unavailable.contains('待办') &&
                      tasks.isEmpty &&
                      !airy)
                    AppEmptyState(
                        variant: EmptyArtVariant.todo,
                        title: S.tr('这一天没有待办'),
                        compact: true)
                  else
                    for (final task in tasks) _todoLine(task),
                ]),
          ),
        ],
      ),
    );
  }

  Widget _summary(int pending, int total, String detail) {
    final t = context.tokens;
    final status = total == 0
        ? S.tr('这一天没有待办')
        : pending == 0
            ? S.tr('当天待办已完成')
            : S.trArgs('还有 {n} 项待办', {'n': pending});
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: CampusCardHeader(
        scene: CampusScene.tasks,
        actions: detail.isEmpty
            ? null
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (total > 0) ...[
                  ExcludeSemantics(
                      child: LinearProgressIndicator(
                          value: (total - pending) / total,
                          minHeight: 5,
                          color: pending == 0 ? t.success : t.ctaFill,
                          backgroundColor: t.ctaFill.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(8))),
                  const SizedBox(height: 6),
                ],
                Text(detail,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textSecondary)),
              ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_label(_selected),
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: t.actionInk,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Semantics(
              liveRegion: true,
              child: Text(status,
                  style: TextStyle(
                      fontSize: 20,
                      height: 1.25,
                      color: t.ink,
                      fontWeight: FontWeight.bold))),
        ]),
      ),
    );
  }

  Widget _calendar() {
    final month = _month;
    final today = DateTime.now();
    final offset = month.weekday - 1;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final weeks = (days + offset + 6) ~/ 7;
    final shortWeek = AppLocale.current == AppLanguage.en &&
        MediaQuery.textScalerOf(context).scale(AppTheme.fontCaption) > 16;
    return AppCard(
      radius: context.designStyle.isClassic ? 16 : AppTheme.radiusLg,
      bordered: true,
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
      child: Column(children: [
        Row(children: [
          IconButton(
              tooltip: S.tr('上个月'),
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_left_rounded),
              color: _faint),
          Expanded(
              child: Center(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                          S.trArgs('{y} 年 {m} 月',
                              {'y': month.year, 'm': month.month}),
                          style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight: FontWeight.w600,
                              color: _text))))),
          IconButton(
              tooltip: S.tr('下个月'),
              onPressed: () => _shiftMonth(1),
              icon: const Icon(Icons.chevron_right_rounded),
              color: _faint),
        ]),
        Row(children: [
          for (final (index, w) in _weekCn.indexed)
            Expanded(
                child: Center(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(shortWeek ? _shortWeekEn[index] : S.tr(w),
                            semanticsLabel: S.tr(w),
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                color: _faint))))),
        ]),
        const SizedBox(height: 6),
        for (int row = 0; row < weeks; row++)
          Row(children: [
            for (int i = row * 7 + 1 - offset; i <= row * 7 + 7 - offset; i++)
              Expanded(
                  child: i < 1 || i > days
                      ? const SizedBox.shrink()
                      : _dayCell(DateTime(month.year, month.month, i), today)),
          ]),
        const SizedBox(height: 8),
        Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 6,
            children: [
              _legendDot(context.dangerColor, S.tr('未完成')),
              _legendDot(context.infoColor, S.tr('课程')),
            ]),
      ]),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(label,
          style: TextStyle(fontSize: AppTheme.fontCaption, color: _faint)),
    ]);
  }

  Widget _dayCell(DateTime day, DateTime today) {
    final n = _counts[day.day]!.pending;
    final c = _counts[day.day]!.courses;
    final t = context.tokens;
    final level = n.clamp(0, 4);
    final selected = DateUtils.isSameDay(day, _selected);
    final isToday = DateUtils.isSameDay(day, today);
    final original =
        context.designStyle.isClassic && !context.isDark && !t.isAiry;
    final bg = selected && t.isAiry
        ? t.accentWash
        : level == 0
            ? Colors.transparent
            : original
                ? _heat[level]
                : Color.alphaBlend(
                    context.dangerColor
                        .withValues(alpha: (t.isAiry ? .05 : .08) * level),
                    context.surfaceColor);
    final fg = selected && t.isAiry
        ? t.actionInk
        : level == 0
            ? _text
            : AppTheme.foregroundOn(bg);
    final mix = t.isAiry ? .10 : .26 + level * .09;
    final caption = [
      _label(day),
      if (isToday) S.tr('今天'),
      if (!_agenda!.unavailable.contains('待办')) S.trArgs('未完成 {n} 项', {'n': n}),
      if (!_agenda!.unavailable.contains('课表')) S.trArgs('{n} 节课', {'n': c}),
    ].join(' · ');
    void choose() => _select(day);
    return Semantics(
      button: true,
      selected: selected,
      label: caption,
      onTap: choose,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('task-day-${Todo.dayKeyOf(day)}'),
        onTap: choose,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          margin: const EdgeInsets.all(2),
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: selected
                      ? context.actionColor
                      : isToday
                          ? _faint
                          : Colors.transparent,
                  width: selected ? 1.6 : 1)),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${day.day}',
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        height: 1.1,
                        fontWeight: isToday || selected
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: fg)),
                if (n > 0 || c > 0) ...[
                  const SizedBox(height: 3),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (n > 0)
                      Text('$n',
                          style: TextStyle(
                              fontSize: 10,
                              height: 1,
                              fontWeight: FontWeight.w600,
                              color: Color.lerp(context.dangerColor, fg, mix))),
                    if (n > 0 && c > 0) const SizedBox(width: 5),
                    if (c > 0)
                      Text('$c',
                          style: TextStyle(
                              fontSize: 10,
                              height: 1,
                              fontWeight: FontWeight.w600,
                              color: Color.lerp(context.infoColor, fg, mix))),
                  ]),
                ],
              ])),
        ),
      ),
    );
  }

  Widget _todoLine(Todo task) {
    final done = task.isDoneOn(_selected);
    final shown = task.displayTimeOn(_selected);
    final time = shown == null
        ? S.tr('全天')
        : '${shown.hour.toString().padLeft(2, '0')}:${shown.minute.toString().padLeft(2, '0')}';
    final title = Text(task.title,
        style: TextStyle(
            fontSize: AppTheme.fontBody,
            color: done ? _faint : _text,
            decoration: done ? TextDecoration.lineThrough : null));
    final when = Row(mainAxisSize: MainAxisSize.min, children: [
      if (task.isRepeating) ...[
        Icon(Icons.repeat_rounded,
            size: 15, color: _faint, semanticLabel: S.tr('重复')),
        const SizedBox(width: 5)
      ],
      Flexible(
          child: Text(time,
              style: TextStyle(fontSize: AppTheme.fontSmall, color: _faint))),
    ]);
    final big = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Icon(done ? Icons.check_circle_rounded : Icons.circle_outlined,
              color: done ? context.actionColor : _faint,
              size: 18,
              semanticLabel: done ? S.tr('已完成') : S.tr('未完成')),
          const SizedBox(width: 9),
          if (big)
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, when]))
          else ...[Expanded(child: title), const SizedBox(width: 8), when],
        ]));
  }
}
