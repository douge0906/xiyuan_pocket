import '../pages/study_links.dart';
import 'action_panel.dart';
import 'style_chrome.dart';
import '../services/study_agenda.dart';
import '../pages/tools/xyl_calendar_page.dart';
import '../pages/brief_settings_page.dart';
import '../services/brief_prefs.dart';
import '../services/chaoxing/chaoxing_sync_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../pages/balance_detail_pages.dart';
import '../services/current_tab.dart';
import '../services/daily_updates.dart';
import '../services/dorm_service.dart';
import '../services/exam_storage.dart';
import '../services/storage_service.dart';
import '../services/tool_navigator.dart';
import '../theme/app_theme.dart';
import 'app_card.dart';
import 'deer_state.dart';

class DeerShortcut extends StatelessWidget {
  const DeerShortcut({super.key});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StyledPageScaffold(
            appBar: AppBar(title: const Text('今日提醒'), actions: [
              Builder(
                  builder: (c) => IconButton(
                      tooltip: '提醒设置',
                      icon: const Icon(Icons.tune),
                      onPressed: () => Navigator.push(
                          c,
                          MaterialPageRoute(
                              builder: (_) => const BriefSettingsPage()))))
            ]),
            body: ListView(children: const [DailyUpdatesCard(expanded: true)]),
          ),
        )),
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: context.textPrimary,
        ),
        icon: const DeerState(DeerMood.daily, size: 38),
        label: const Text('锡小鹿 · 今日提醒',
            style: TextStyle(
                fontSize: AppTheme.fontSmall, fontWeight: FontWeight.w600)),
      );
}

/// 私人提醒只读本机缓存，不写入公共资讯、搜索索引或未读计数。
class DailyUpdatesCard extends StatefulWidget {
  const DailyUpdatesCard({super.key, this.expanded = false});
  final bool expanded;
  @override
  State<DailyUpdatesCard> createState() => _DailyUpdatesCardState();
}

class _DailyUpdatesCardState extends State<DailyUpdatesCard>
    with WidgetsBindingObserver {
  late final void Function() _removeTab;
  final _sources = Listenable.merge([
    StorageService.accountRevision,
    StorageService.gradeRevision,
    todoChanges,
    BriefPrefs.revision,
    ChaoxingSyncService.revision,
    ExamStorage.revision,
    DormStore.current,
    DormService.electricityRevision,
  ]);
  int _request = 0;
  int _account = -1;
  late BriefPrefs prefs;
  bool quiet = false;
  double? card;
  List<CxTaskRow> works = [];
  GradeNotice? _grade;
  List<ExamCountdown> _exams = [];
  DormInfo? _dorm;
  ElectricityEstimate? _estimate;
  Timer? _timer;
  StudyAgenda? _agenda;
  bool _opening = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _sources.addListener(_reload);
    _removeTab = CurrentTab.addListener((page) {
      if (page == NavPageRef.message) _reload();
    });
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 仅当用户当前正停留在消息 Tab 或独立展开页时立即重载，避免在首页/课表切前台白读 8 份缓存；
    // 用户稍后切回消息 Tab 时 CurrentTab 监听会自动触发 _reload()。
    if (state == AppLifecycleState.resumed &&
        (widget.expanded ||
            CurrentTab.current == null ||
            CurrentTab.current == NavPageRef.message)) {
      _reload();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _removeTab();
    _sources.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final id = ++_request;
    final account = StorageService.accountRevision.value;
    if (_loaded && _account != account) setState(() => _loaded = false);
    final owner = await StorageService.accountOwner();
    final options = await BriefPrefs.load();
    final agenda = widget.expanded ? await StudyAgenda.load() : null;
    final balance = owner == null ? null : await DormService.loadCardCache();
    final assignments = owner != null &&
            options['work'] > 0 &&
            await ChaoxingSyncService.isBound()
        ? await ChaoxingSyncService.works()
        : <CxTaskRow>[];
    final grades = owner == null ? null : await StorageService.loadGradeCache();
    final exams = owner == null
        ? const <ExamCountdown>[]
        : await ExamStorage.upcomingExamDays();
    final dorm = owner == null ? null : await DormStore.load(publish: false);
    final points = dorm == null
        ? const <ElectricityPoint>[]
        : await DormService.loadElecPoints(dorm: dorm);
    if (!mounted ||
        id != _request ||
        account != StorageService.accountRevision.value) {
      return;
    }
    final now = DateTime.now();
    final estimate = ElectricityEstimate.from(points, now);
    setState(() {
      _agenda = agenda;
      _loaded = true;
      _account = account;
      prefs = options;
      quiet = prefs.quiet(now);
      final saved = prefs.balanceAt;
      card = saved != null &&
              !saved.isAfter(now) &&
              now.difference(saved).inHours < 48 &&
              balance != null &&
              prefs['card'] > 0 &&
              balance <= prefs['card']
          ? balance
          : null;
      works = assignments
          .where((w) =>
              w.isTodo &&
              w.deadline != null &&
              w.deadline!.isAfter(now) &&
              (prefs['work'] == 1
                  ? DateUtils.isSameDay(now, w.deadline)
                  : w.deadline!.difference(now) <= const Duration(hours: 24)))
          .toList()
        ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
      _grade = prefs['grade'] < 0 ? null : GradeNotice.recent(grades, now);
      _exams = exams
          .where((e) => prefs['exam'] > 0 && e.daysLeft <= prefs['exam'])
          .toList();
      _dorm = dorm;
      _estimate = estimate;
    });

    // 跨日、考试结束及缓存过期时重读，不轮询校园网。
    final times = [
      DateTime(now.year, now.month, now.day + 1),
      for (final target in BriefPrefs.targets)
        if (prefs.postponed(target) case final t?) t,
      if (prefs.boundary(now) case final t?) t,
      if (prefs.balanceAt case final t?) t.add(const Duration(hours: 48)),
      for (final a in assignments)
        if (a.deadline case final t?) ...[
          t,
          t.subtract(const Duration(hours: 24))
        ],
      for (final exam in _exams)
        if (exam.endsAt != null) exam.endsAt!,
      if (_grade != null) _grade!.at.add(const Duration(hours: 48)),
      if (estimate != null) estimate.point.time.add(const Duration(hours: 48)),
    ].where((t) => t.isAfter(now)).toList()
      ..sort();
    _timer?.cancel();
    _timer = Timer(times.first.difference(now), _reload);
  }

  Future<void> _open(String target, {VoidCallback? onViewed}) async {
    if (_opening || _account != StorageService.accountRevision.value) return;
    _opening = true;
    try {
      if (target == 'card') {
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => CardBalancePage(balance: card!)));
        onViewed?.call();
        return;
      }
      if (target != 'electricity') {
        await ToolNavigator.open(context, target, onViewed: onViewed);
        return;
      }
      final dorm = _dorm;
      if (dorm == null) return;
      final account = _account;
      final info = await DormService.loadElecCache(dorm);
      if (!mounted ||
          account != StorageService.accountRevision.value ||
          dorm != _dorm) {
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ElectricityPage(info: info, dorm: dorm),
      ));
      onViewed?.call();
    } finally {
      _opening = false;
    }
  }

  Widget _row(IconData icon, String title, String detail, String target) {
    final options = prefs;
    final epoch = _account;
    final now = DateTime.now();
    final stamp = BriefPrefs.signature(switch (target) {
      'card' => [card],
      'grade_push' => [_grade?.at, _grade?.count],
      'electricity' => [
          _dorm?.campus,
          _dorm?.buildingValue,
          _dorm?.room,
          _estimate?.point.balance,
          title
        ],
      'exam_query' => [
          DateUtils.dateOnly(now),
          for (final e in _exams) ...[e.date, e.name, e.classroom, e.startTime]
        ],
      _ => [
          for (final w in works) ...[w.title, w.deadline]
        ]
    });
    if (options.hidden(target, stamp, now)) return const SizedBox.shrink();
    return InkWell(
        onTap: () => _open(target, onViewed: () {
              if (mounted &&
                  options['auto'] == 1 &&
                  epoch == StorageService.accountRevision.value) {
                unawaited(options.dismiss(target, stamp));
              }
            }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Icon(icon, color: context.actionColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.w600)),
                  Text(detail,
                      style: TextStyle(
                          color: context.textSecondary,
                          fontSize: AppTheme.fontSmall)),
                ])),
            if (widget.expanded)
              IconButton(
                  tooltip: '稍后提醒或标记已处理',
                  onPressed: () async {
                    final v = await pickAction(
                        context,
                        title,
                        [
                          panelItem('1 小时后再显示', Icons.snooze, id: 'hour'),
                          panelItem('明早 8 点再显示', Icons.wb_sunny_outlined,
                              id: 'morning'),
                          panelItem('标记已处理', Icons.done_rounded, id: 'done')
                        ],
                        caption: '只调整应用内提醒，过期事项自动移除');
                    if (!mounted ||
                        v == null ||
                        epoch != StorageService.accountRevision.value) {
                      return;
                    }
                    if (v == 'done') {
                      await options.dismiss(target, stamp);
                      return;
                    }
                    final time = DateTime.now();
                    final until = v == 'hour'
                        ? time.add(const Duration(hours: 1))
                        : DateTime(time.year, time.month, time.day + 1, 8);
                    await options.snooze(target, stamp, until);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content:
                              Text(v == 'hour' ? '已推迟 1 小时' : '已推迟到明早 8 点')));
                    }
                  },
                  icon: const Icon(Icons.more_horiz_rounded))
            else
              Icon(Icons.chevron_right, size: 18, color: context.textSecondary),
          ]),
        ));
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return widget.expanded
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink();
    }
    if (quiet && !widget.expanded) return const SizedBox.shrink();
    final exam = _exams.firstOrNull;
    final low = prefs['elec'] > 0 &&
        (_estimate?.point.balance ?? double.infinity) <= prefs['elec'];
    final soon = prefs['days'] > 0 &&
        (_estimate?.days ?? double.infinity) <= prefs['days'];
    final rows = [
      if (_grade case final grade?)
        _row(
            Icons.assessment_outlined,
            '${grade.count} 门成绩新增或变更',
            [
              if (prefs['grade'] > 0) grade.describe(prefs['grade']),
              '${updateTime(grade.at)} 同步时发现'
            ].where((s) => s.isNotEmpty).join('\n'),
            'grade_push'),
      if (exam != null)
        _row(
            Icons.event_outlined,
            '${exam.daysLeft == 0 ? '今天' : exam.daysLeft == 1 ? '明天' : '${exam.daysLeft} 天后'} · ${exam.name}',
            [
              exam.startTime,
              exam.classroom,
              if (_exams.length > 1) '另有 ${_exams.length - 1} 场'
            ].where((s) => s.isNotEmpty).join(' · '),
            'exam_query'),
      if (card != null)
        _row(
            Icons.credit_card,
            '一卡通余额偏低',
            '余额 ${card!.toStringAsFixed(2)} 元 · ${updateTime(prefs.balanceAt!)}',
            'card'),
      if (works.isNotEmpty)
        _row(
            Icons.assignment_outlined,
            '${works.length} 项作业即将截止',
            '${works.first.title} · ${updateTime(works.first.deadline!)}',
            'chaoxing_sync'),
      if (_estimate case final e? when low || soon || widget.expanded)
        _row(
            Icons.bolt_rounded,
            low
                ? '宿舍电费余额偏低（≤${prefs['elec']} 元）'
                : soon
                    ? '宿舍电费即将用完'
                    : '宿舍电费',
            '${e.forecast}\n截至 ${updateTime(e.point.time)}',
            'electricity'),
    ]..removeWhere((w) => w is SizedBox);
    if (rows.isEmpty && !widget.expanded) return const SizedBox.shrink();
    return AppCard(
      margin: widget.expanded ? const EdgeInsets.fromLTRB(14, 8, 14, 6) : const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(14),
      radius: AppTheme.radiusMd,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          DeerState(DeerMood.daily, size: widget.expanded ? 62 : 36),
          const SizedBox(width: 10),
          Expanded(
              child: Text(widget.expanded ? '锡小鹿' : '锡小鹿 · 今日提醒',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: context.textPrimary))),
        ]),
        if (widget.expanded && _agenda != null)
          Builder(builder: (ctx) {
            final lines = _agenda!
                .day(DateTime.now())
                .where((v) => !v.startsWith('考试 · '))
                .toList();
            if (lines.isEmpty) return const SizedBox.shrink();
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  Text('今天的课与待办 · ${lines.length}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  for (final line in lines.take(3))
                    Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(line)),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                          onPressed: () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const XylCalendarPage(monthly: true)));
                            if (mounted) _reload();
                          },
                          child: Text(lines.length > 3 ? '查看全部日程' : '查看月历'))),
                  Divider(color: context.borderColor)
                ]);
          }),
        ...rows,
        if (widget.expanded) ...[
          if (rows.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('暂时没有新提醒')),
          Text('根据本机同步记录生成。成绩变化和余额保留 48 小时，点击右上角可调整提醒。',
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textSecondary,
                  height: 1.5)),
          Wrap(children: [
            if (_grade == null)
              TextButton(
                  onPressed: () => _open('grade_push'),
                  child: const Text('成绩查询')),
            if (exam == null)
              TextButton(
                  onPressed: () => _open('exam_query'),
                  child: const Text('考试安排')),
          ]),
        ],
      ]),
    );
  }
}
