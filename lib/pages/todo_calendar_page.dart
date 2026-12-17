import 'todo_manager_page.dart';
import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../models/course_model.dart';
import '../repositories/todo_repository.dart';
import '../services/app_locale.dart';
import '../services/chaoxing/chaoxing_sync_service.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/state_views.dart';
import '../widgets/style_chrome.dart';

/// 待办日历（2026-10-18 新增）。
///
/// 上半部分是月历：**有任务的日子按当天未完成数量染红，从很淡到很深**
/// （1 件 → 最淡，4 件及以上 → 最深）。下半部分是选中那天的待办清单。
///
/// 只做「看」，不做拖拽改期：改期在详情/编辑里做，避免误触。
class TodoCalendarPage extends StatefulWidget {
  const TodoCalendarPage({super.key, this.initialDate});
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

class _TodoCalendarPageState extends State<TodoCalendarPage> {
  static const _weekCn = ['一', '二', '三', '四', '五', '六', '日'];

  /// 红色由浅到深四档（0 件不着色）。
  static const List<Color> _heat = [
    Color(0x00FFFFFF), // 0
    Color(0xFFFDEDED), // 1
    Color(0xFFF8CFCF), // 2
    Color(0xFFEFA9A9), // 3
    Color(0xFFDB7070), // 4+
  ];

  late DateTime _month;
  late DateTime _selected;
  List<Todo> _all = const <Todo>[];
  List<Course> _courses = const <Course>[];
  DateTime? _semesterStart;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDate ?? DateTime.now();
    _selected = DateTime(now.year, now.month, now.day);
    _month = DateTime(now.year, now.month);
    ChaoxingSyncService.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ChaoxingSyncService.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await TodoRepository.instance.getAll();
    final courses = await CourseStorage.loadCourses();
    final start = await CourseStorage.loadSemesterStart();
    if (!mounted) return;
    setState(() {
      _all = all;
      _courses = courses;
      _semesterStart = start;
      _loading = false;
    });
  }

  Color get _faint => context.textTertiary;
  Color get _text => context.textPrimary;

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 每一天「未完成」的待办数量（重复任务按规则展开计算）。
  Map<String, int> get _counts {
    final map = <String, int>{};
    // 只统计当月前后一格范围内，避免每次遍历几十年的日期。
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    for (var d = first;
        !d.isAfter(last);
        d = DateTime(d.year, d.month, d.day + 1)) {
      var n = 0;
      for (final t in _all) {
        if (t.occursOn(d) && !t.isDoneOn(d)) n++;
      }
      if (n > 0) map[_key(d)] = n;
    }
    return map;
  }

  /// 每一天的**课程节数**（与待办联动展示，2026-10-20）。
  ///
  /// 周次用课表自己的开学日算，和课表页保持同一套（CourseStorage.teachingWeek）。
  Map<String, int> get _courseCounts {
    final start = _semesterStart;
    if (start == null || _courses.isEmpty) return const <String, int>{};
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    final map = <String, int>{};
    for (var d = first;
        !d.isAfter(last);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final week = CourseStorage.teachingWeek(d, start);
      var n = 0;
      for (final c in _courses) {
        if (c.occursOn(d.weekday, week)) n++;
      }
      if (n > 0) map[_key(d)] = n;
    }
    return map;
  }

  List<String> _courseNamesOf(DateTime day) {
    final start = _semesterStart;
    if (start == null) return const <String>[];
    final week = CourseStorage.teachingWeek(day, start);
    final names = <String>[];
    for (final c in _courses) {
      if (c.occursOn(day.weekday, week)) names.add(c.name);
    }
    return names;
  }

  List<Todo> _todosOf(DateTime day) {
    final list = _all.where((t) => t.occursOn(day)).toList()
      ..sort((a, b) {
        // 🔴 时间口径与首页统一：`reminderTime ?? dueAt`。
        //
        // 原来这里用 `dueAt ?? date`，首页用 `reminderTime ?? dueAt` ——
        // 同一份数据两个页面排序结果不同，同一条待办在日历和首页的
        // 相对位置对不上，用户会以为数据乱了。
        //
        // 重复待办的 date 只是**起始日**，排序时用 dueAt/reminderTime
        // （当天具体时刻）才符合「这一天的时间线」直觉。
        final ad = a.reminderTime ?? a.dueAt ?? a.date;
        final bd = b.reminderTime ?? b.dueAt ?? b.date;
        return ad.compareTo(bd);
      });
    return list;
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _selected = DateTime(now.year, now.month, now.day);
      _month = DateTime(now.year, now.month);
    });
  }

  @override
  Widget build(BuildContext context) {
    final counts = _counts;
    final courseCounts = _courseCounts;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = DateTime(_month.year, _month.month, 1).weekday - 1;
    final today = DateTime.now();

    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      cells.add(_dayCell(DateTime(_month.year, _month.month, day), today,
          counts, courseCounts));
    }
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox.shrink());
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(Row(
        children: [
          for (var j = 0; j < 7; j++)
            Expanded(
              child:
                  i + j < cells.length ? cells[i + j] : const SizedBox.shrink(),
            ),
        ],
      ));
    }

    final dayTodos = _todosOf(_selected);
    final courseNames = _courseNamesOf(_selected);

    return StyledPageScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text(
          S.tr('待办日历'),
          style: TextStyle(
              fontSize: AppTheme.fontTitle,
              fontWeight: FontWeight.bold,
              color: _text),
        ),
        iconTheme: IconThemeData(color: _text),
        actions: [
          IconButton(
              icon: const Icon(Icons.checklist_rounded),
              tooltip: '待办管理',
              onPressed: () async {
                await Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const TodoManagerPage()));
                if (mounted) await _load();
              }),
          TextButton(
            onPressed: _goToday,
            child: Text(S.tr('今天'),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.actionColor)),
          ),
        ],
      ),
      body: _loading
          ? const LoadingState()
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              children: [
                AppCard(
                  radius:
                      context.designStyle.isClassic ? 16 : AppTheme.radiusLg,
                  bordered: true,
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: S.tr('上个月'),
                            onPressed: () => _shiftMonth(-1),
                            icon: const Icon(Icons.chevron_left_rounded,
                                size: 22),
                            color: _faint,
                            visualDensity: VisualDensity.compact,
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                S.trArgs('{y} 年 {m} 月',
                                    {'y': _month.year, 'm': _month.month}),
                                style: TextStyle(
                                    fontSize: AppTheme.fontBody,
                                    fontWeight: FontWeight.w600,
                                    color: _text),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: S.tr('下个月'),
                            onPressed: () => _shiftMonth(1),
                            icon: const Icon(Icons.chevron_right_rounded,
                                size: 22),
                            color: _faint,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          for (final w in _weekCn)
                            Expanded(
                              child: Center(
                                child: Text(S.tr(w),
                                    style: TextStyle(
                                        fontSize: AppTheme.fontCaption,
                                        color: _faint)),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // 图例：说清两种数字各代表什么
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _legendDot(context.dangerColor, S.tr('待办')),
                          const SizedBox(width: 14),
                          _legendDot(context.infoColor, S.tr('课程')),
                        ],
                      ),
                      const SizedBox(height: 2),
                      ...rows,
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 下半部分：选中那天的待办
                AppCard(
                  radius:
                      context.designStyle.isClassic ? 16 : AppTheme.radiusLg,
                  bordered: true,
                  patchIndex: 1,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            S.trArgs('{m} 月 {d} 日 · 周{wd}', {
                              'm': _selected.month,
                              'd': _selected.day,
                              'wd': S.tr(_weekCn[_selected.weekday - 1]),
                            }),
                            style: TextStyle(
                                fontSize: AppTheme.fontBody,
                                fontWeight: FontWeight.w600,
                                color: _text),
                          ),
                          Text(
                            S.trArgs('{n} 条待办 · {c} 节课', {
                              'n': dayTodos.length,
                              'c': courseNames.length,
                            }),
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall, color: _faint),
                          ),
                        ],
                      ),
                      if (courseNames.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          S.trArgs(
                              '课程：{names}', {'names': courseNames.join(' · ')}),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              height: 1.5,
                              color: context.infoColor),
                        ),
                      ],
                      const SizedBox(height: 6),
                      if (dayTodos.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(S.tr('这一天没有待办'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall, color: _faint)),
                        )
                      else
                        for (final t in dayTodos) _todoLine(t),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(fontSize: AppTheme.fontCaption, color: _faint)),
      ],
    );
  }

  Widget _dayCell(DateTime day, DateTime today, Map<String, int> counts,
      Map<String, int> courseCounts) {
    final n = counts[_key(day)] ?? 0;
    final c = courseCounts[_key(day)] ?? 0;
    final level = n == 0 ? 0 : (n >= 4 ? 4 : n);
    // 经典日间保留原色阶，其余跟随卡片底色，避免深色模式混入浅粉底。
    final bg = level == 0
        ? Colors.transparent
        : context.designStyle.isClassic && !context.isDark
            ? _heat[level]
            : Color.alphaBlend(
                context.dangerColor.withValues(alpha: 0.08 * level),
                context.surfaceColor,
              );
    final selected = _key(day) == _key(_selected);
    final isToday = _key(day) == _key(today);
    // 亮底用深色数字，暗底提亮；保留待办、课程的红蓝区分。
    final fg = level == 0 ? _text : AppTheme.foregroundOn(bg);
    final mix = 0.26 + level * 0.09;
    final todoFg = Color.lerp(context.dangerColor, fg, mix);
    final courseFg = Color.lerp(context.infoColor, fg, mix);

    return GestureDetector(
      onTap: () => setState(() => _selected = day),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? context.actionColor
                  : (isToday ? _faint : Colors.transparent),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    height: 1.1,
                    fontWeight:
                        isToday || selected ? FontWeight.w600 : FontWeight.w400,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                // 同一个格子里两个数：左边红=待办，右边蓝=课程（图例在上方）
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (n > 0)
                      Text('$n',
                          style:
                              TextStyle(fontSize: 9, height: 1, color: todoFg)),
                    if (n > 0 && c > 0) const SizedBox(width: 4),
                    if (c > 0)
                      Text('$c',
                          style: TextStyle(
                              fontSize: 9, height: 1, color: courseFg)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _todoLine(Todo t) {
    final done = t.isDoneOn(_selected);
    // 与 _todosOf 的排序口径保持一致（reminderTime ?? dueAt）。
    // 课程待办只写 reminderTime 不写 dueAt，只看 dueAt 会全部显示成「全天」。
    final t0 = t.isLearningWork && !DateUtils.isSameDay(_selected, t.dueAt)
        ? null
        : t.reminderTime ?? t.dueAt;
    final time = t0 != null
        ? '${t0.hour.toString().padLeft(2, '0')}:'
            '${t0.minute.toString().padLeft(2, '0')}'
        : S.tr('全天');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(
              color: done ? context.actionColor : Colors.transparent,
              border: Border.all(
                color: done ? context.actionColor : _faint,
                width: 1.4,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: done
                ? Icon(Icons.check_rounded,
                    size: 11, color: AppTheme.foregroundOn(context.actionColor))
                : null,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: done ? _faint : _text,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                if (t.isRepeating) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.repeat_rounded, size: 12, color: _faint),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(time,
              style: TextStyle(fontSize: AppTheme.fontSmall, color: _faint)),
        ],
      ),
    );
  }
}
