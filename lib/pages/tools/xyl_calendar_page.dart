import '../../widgets/empty_state_art.dart';
import '../../widgets/campus_card_header.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/feature_tip.dart';
import '../../services/study_agenda.dart';
import '../../services/storage_service.dart';
import '../../widgets/action_panel.dart';
import '../study_links.dart';
import '../../services/course_storage.dart';
import '../../services/exam_storage.dart';
import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/ui_prefs.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';

/// 无锡学院校历（独立页面，2026-2027 学年）。
///
/// 数据取自学校官方《2026～2027学年校历》，两学期各 25 行（周次行 + 假期行）。
/// 配色沿用官方校历的习惯并映射到 App 语义色：
///   - 周一~周五：正文色；周六/周日：红色；假期期间的 7 天全部红色
///   - 周次 / 寒假 / 暑假与今天的圆形标记沿用信息色，轻盈紫试用时使用主题色。
///
class XylCalendarPage extends StatefulWidget {
  const XylCalendarPage(
      {super.key,
      this.monthly = false,
      this.now = DateTime.now,
      this.loadAgenda = StudyAgenda.load});
  final DateTime Function() now;
  final Future<StudyAgenda> Function() loadAgenda;
  final bool monthly;

  @override
  State<XylCalendarPage> createState() => _XylCalendarPageState();
}

/// 每行一周，跨月时按实际日期展示两个月。
class _CalRow {
  final String month;
  final String week;
  final List<int> days;
  final bool vacation;
  final int? holidayCol;
  final String? holidayName;

  const _CalRow(
    this.month,
    this.week,
    this.days, {
    this.vacation = false,
    this.holidayCol,
    this.holidayName,
  });
}

class _XylCalendarPageState extends State<XylCalendarPage>
    with WidgetsBindingObserver {
  /// 第一学期第一行（含开学前那一周）的周一。
  static final DateTime _term1Start = DateTime(2026, 8, 31);
  static final DateTime _term2Start = DateTime(2027, 2, 22);

  static const List<String> _termNames = ['第一学期', '第二学期'];
  static const List<String> _termNotes = [
    '2026 级本科新生 9 月 3 日报到；其他年级 9 月 5、6 日报到，9 月 7 日开始上课。',
    '2027 年 2 月 20、21 日报到，2 月 22 日开始上课。',
  ];

  /// 教学周总数：两学期各 19 周（寒假/暑假行不计）。
  static const int _teachingWeeks = 19;

  /// 第一学期：九月 ~ 次年二月（含寒假）
  static const List<_CalRow> _term1 = [
    _CalRow('九月', '', [31, 1, 2, 3, 4, 5, 6]),
    _CalRow('九月', '1', [7, 8, 9, 10, 11, 12, 13]),
    _CalRow('九月', '2', [14, 15, 16, 17, 18, 19, 20]),
    _CalRow('九月', '3', [21, 22, 23, 24, 25, 26, 27],
        holidayCol: 4, holidayName: '中秋'),
    _CalRow('十月', '4', [28, 29, 30, 1, 2, 3, 4],
        holidayCol: 3, holidayName: '国庆'),
    _CalRow('十月', '5', [5, 6, 7, 8, 9, 10, 11]),
    _CalRow('十月', '6', [12, 13, 14, 15, 16, 17, 18]),
    _CalRow('十月', '7', [19, 20, 21, 22, 23, 24, 25]),
    _CalRow('十一月', '8', [26, 27, 28, 29, 30, 31, 1]),
    _CalRow('十一月', '9', [2, 3, 4, 5, 6, 7, 8]),
    _CalRow('十一月', '10', [9, 10, 11, 12, 13, 14, 15]),
    _CalRow('十一月', '11', [16, 17, 18, 19, 20, 21, 22]),
    _CalRow('十一月', '12', [23, 24, 25, 26, 27, 28, 29]),
    _CalRow('十二月', '13', [30, 1, 2, 3, 4, 5, 6]),
    _CalRow('十二月', '14', [7, 8, 9, 10, 11, 12, 13]),
    _CalRow('十二月', '15', [14, 15, 16, 17, 18, 19, 20]),
    _CalRow('十二月', '16', [21, 22, 23, 24, 25, 26, 27]),
    _CalRow('一月', '17', [28, 29, 30, 31, 1, 2, 3],
        holidayCol: 4, holidayName: '元旦'),
    _CalRow('一月', '18', [4, 5, 6, 7, 8, 9, 10]),
    _CalRow('一月', '19', [11, 12, 13, 14, 15, 16, 17]),
    _CalRow('一月', '寒假', [18, 19, 20, 21, 22, 23, 24], vacation: true),
    _CalRow('一月', '寒假', [25, 26, 27, 28, 29, 30, 31], vacation: true),
    _CalRow('二月', '寒假', [1, 2, 3, 4, 5, 6, 7],
        vacation: true, holidayCol: 5, holidayName: '春节'),
    _CalRow('二月', '寒假', [8, 9, 10, 11, 12, 13, 14], vacation: true),
    _CalRow('二月', '寒假', [15, 16, 17, 18, 19, 20, 21], vacation: true),
  ];

  /// 第二学期：二月 ~ 八月（含暑假）
  static const List<_CalRow> _term2 = [
    _CalRow('二月', '1', [22, 23, 24, 25, 26, 27, 28]),
    _CalRow('三月', '2', [1, 2, 3, 4, 5, 6, 7]),
    _CalRow('三月', '3', [8, 9, 10, 11, 12, 13, 14]),
    _CalRow('三月', '4', [15, 16, 17, 18, 19, 20, 21]),
    _CalRow('三月', '5', [22, 23, 24, 25, 26, 27, 28]),
    _CalRow('四月', '6', [29, 30, 31, 1, 2, 3, 4]),
    _CalRow('四月', '7', [5, 6, 7, 8, 9, 10, 11],
        holidayCol: 0, holidayName: '清明'),
    _CalRow('四月', '8', [12, 13, 14, 15, 16, 17, 18]),
    _CalRow('四月', '9', [19, 20, 21, 22, 23, 24, 25]),
    _CalRow('五月', '10', [26, 27, 28, 29, 30, 1, 2],
        holidayCol: 5, holidayName: '劳动'),
    _CalRow('五月', '11', [3, 4, 5, 6, 7, 8, 9]),
    _CalRow('五月', '12', [10, 11, 12, 13, 14, 15, 16]),
    _CalRow('五月', '13', [17, 18, 19, 20, 21, 22, 23]),
    _CalRow('五月', '14', [24, 25, 26, 27, 28, 29, 30]),
    _CalRow('六月', '15', [31, 1, 2, 3, 4, 5, 6]),
    _CalRow('六月', '16', [7, 8, 9, 10, 11, 12, 13],
        holidayCol: 2, holidayName: '端午'),
    _CalRow('六月', '17', [14, 15, 16, 17, 18, 19, 20]),
    _CalRow('六月', '18', [21, 22, 23, 24, 25, 26, 27]),
    _CalRow('七月', '19', [28, 29, 30, 1, 2, 3, 4]),
    _CalRow('七月', '暑假', [5, 6, 7, 8, 9, 10, 11], vacation: true),
    _CalRow('七月', '暑假', [12, 13, 14, 15, 16, 17, 18], vacation: true),
    _CalRow('七月', '暑假', [19, 20, 21, 22, 23, 24, 25], vacation: true),
    _CalRow('八月', '暑假', [26, 27, 28, 29, 30, 31, 1], vacation: true),
    _CalRow('八月', '暑假', [2, 3, 4, 5, 6, 7, 8], vacation: true),
    _CalRow('八月', '暑假', [9, 10, 11, 12, 13, 14, 15], vacation: true),
  ];

  // 列宽：月份列要放下「十一月」三字（fontCaption ≈ 11），40 够用；
  // 周次列要放下「寒假」两字，32 够用。剩下列宽由空间均分。
  static const double _monthW = 40;
  static const double _weekW = 32;
  static const double _rowH = 36;

  late int _term;

  @override
  void initState() {
    super.initState();
    _monthly = widget.monthly;
    WidgetsBinding.instance.addObserver(this);
    _selectTerm(_termFor(_today) ?? 0);
    StorageService.accountRevision.addListener(_refreshAgenda);
    ExamStorage.revision.addListener(_refreshAgenda);
    todoChanges.addListener(_refreshAgenda);
    _refreshAgenda();
  }

  StudyAgenda? _agenda;
  int _seq = 0;
  bool _monthly = false;
  bool _personal = true;
  late DateTime _month;
  @override
  void dispose() {
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    StorageService.accountRevision.removeListener(_refreshAgenda);
    ExamStorage.revision.removeListener(_refreshAgenda);
    todoChanges.removeListener(_refreshAgenda);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _refreshAgenda();
    }
  }

  Future<void> _refreshAgenda() async {
    final seq = ++_seq;
    if (_agenda != null) setState(() => _agenda = null);
    if (!_personal) return;
    final a = await widget.loadAgenda();
    if (mounted && seq == _seq) setState(() => _agenda = a);
  }

  bool get _english => AppLocale.current == AppLanguage.en;
  final _todayAnchor = GlobalKey();
  final _scroll = ScrollController();
  Color get _calendarAccent =>
      context.tokens.isAiry ? context.tokens.ctaFill : context.infoColor;
  DateTime get _today => DateUtils.dateOnly(widget.now());
  DateTime get _last =>
      DateUtils.addDaysToDate(_termStart, 7 * _rows.length - 1);
  DateTime get _vacation => DateUtils.addDaysToDate(
      _termStart, _rows.indexWhere((r) => r.vacation) * 7);

  static int _days(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  static int? _termFor(DateTime date) {
    for (var i = 0; i < 2; i++) {
      final start = i == 0 ? _term1Start : _term2Start;
      final span = (i == 0 ? _term1 : _term2).length * 7;
      final delta = _days(start, date);
      if (delta >= 0 && delta < span) return i;
    }
    return null;
  }

  void _selectTerm(int term) {
    _term = term;
    final today = _today;
    final initial = today.isBefore(_termStart) || today.isAfter(_last)
        ? DateUtils.addDaysToDate(_termStart, 6)
        : today;
    _month = DateTime(initial.year, initial.month);
  }

  void _goToday() {
    final term = _termFor(_today);
    if (term == null) return;
    setState(() => _selectTerm(term));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _todayAnchor.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(target,
          alignment: .4,
          curve: AppTheme.curveStandard,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : UiPrefs.dur(const Duration(milliseconds: 280)));
    });
  }

  String _monthName(int n) => _english
      ? const [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec'
        ][n - 1]
      : '$n';

  String _dateLabel(DateTime date) =>
      S.trArgs('{m} 月 {d} 日', {'m': _monthName(date.month), 'd': date.day});

  String _status() {
    final today = _today;
    if (today.isBefore(_termStart)) return S.tr('尚未开始');
    if (today.isAfter(_last)) return S.tr('已结束');
    final row = _rows[_days(_termStart, today) ~/ 7];
    if (row.vacation) return S.tr(row.week);
    if (row.week.isEmpty) return S.tr('报到周');
    return S.trArgs('第 {n} 周', {'n': row.week});
  }

  int? _currentWeekIndex() {
    final days = _days(_termStart, _today);
    return days < 0 || days >= 7 * _rows.length
        ? null
        : int.tryParse(_rows[days ~/ 7].week);
  }

  List<String> _reminders() {
    final today = _today;
    // 报到周还没有课。以校历标注的第 1 周周一为准，寒假衔接第二学期。
    final start = DateUtils.addDaysToDate(
        _termStart, 7 * _rows.indexWhere((row) => row.week == '1'));
    final untilClass = _days(today, start);
    if (untilClass > 0) {
      return [
        untilClass == 1
            ? S.tr('明天开课')
            : S.trArgs('距开课 {n} 天', {'n': untilClass})
      ];
    }
    final vacation = _vacation;
    if (_term == 0 &&
        !today.isBefore(vacation) &&
        today.isBefore(_term2Start)) {
      final remaining = _days(today, _term2Start);
      return [
        remaining == 1
            ? S.tr('明天开课')
            : S.trArgs('距下学期开课 {n} 天', {'n': remaining})
      ];
    }
    final days = _days(today, vacation);
    final items = <String>[];
    if (days == 1) {
      items.add(S.tr(_term == 0 ? '明天放寒假' : '明天放暑假'));
    } else if (days > 1) {
      items.add(S.trArgs(_term == 0 ? '距寒假 {n} 天' : '距暑假 {n} 天', {'n': days}));
    }
    if (!_personal || _agenda == null || days <= 0) return items;
    for (final exam in ExamStorage.upcoming(_agenda!.exams, widget.now())) {
      final date = DateUtils.addDaysToDate(today, exam.daysLeft);
      if (exam.daysLeft < 0 ||
          date.isBefore(_termStart) ||
          !date.isBefore(vacation)) {
        continue;
      }
      final diff = _days(today, CourseStorage.mondayOf(date));
      items.add(diff <= 0
          ? S.tr('本周有考试')
          : diff <= 7
              ? S.tr('下周有考试')
              : S.trArgs('距最近考试周 {n} 天', {'n': diff}));
      break;
    }
    return items;
  }

  Widget _personalToggle() {
    final missing =
        _agenda?.unavailable.map(S.tr).join(_english ? ', ' : '、') ?? '';
    return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(S.tr('个人日程')),
        subtitle: Text(!_personal
            ? S.tr('个人日程已隐藏')
            : _agenda == null
                ? S.tr('正在读取本机日程')
                : missing.isNotEmpty
                    ? S.trArgs('{items}暂不可用', {'items': missing})
                    : S.tr(_monthly ? '圆点表示当天有课程、考试或未完成待办' : '点日期查看课表或加待办')),
        value: _personal,
        onChanged: (v) {
          setState(() => _personal = v);
          _refreshAgenda();
        });
  }

  Widget _dateButton(DateTime date,
      {required Widget child,
      required bool today,
      String? holiday,
      bool marked = false}) {
    return Semantics(
      key: today ? _todayAnchor : null,
      button: true,
      label: [
        _dateLabel(date),
        if (today) S.tr('今天'),
        if (holiday != null) S.tr(holiday),
        if (marked) S.tr('有日程')
      ].join(' · '),
      child: InkWell(
        onTap: () => _openDay(date),
        borderRadius: BorderRadius.circular(context.tokens.radiusSm),
        child: ExcludeSemantics(child: child),
      ),
    );
  }

  Widget _monthView(BuildContext context) {
    final next = DateTime(_month.year, _month.month + 1);
    final offset = _month.weekday - 1;
    final count = DateUtils.getDaysInMonth(_month.year, _month.month);
    final todayDate = _today;
    final accent = _calendarAccent;
    final holidays = <String>[];

    Widget cell(int n) {
      if (n < 1 || n > count) return const SizedBox.shrink();
      final date = DateTime(_month.year, _month.month, n);
      if (date.isBefore(_termStart) || date.isAfter(_last)) {
        return const SizedBox.shrink();
      }
      final row = _rows[_days(_termStart, date) ~/ 7];
      final holiday =
          row.holidayCol == date.weekday - 1 ? row.holidayName : null;
      if (holiday != null) {
        holidays.add('${_dateLabel(date)} · ${S.tr(holiday)}');
      }
      final marked = _personal && (_agenda?.day(date).isNotEmpty ?? false);
      final today = DateUtils.isSameDay(date, todayDate);
      final red = row.vacation || date.weekday > 5 || holiday != null;
      return _dateButton(date,
          today: today,
          holiday: holiday,
          marked: marked,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                  height: 34,
                  width: 34,
                  alignment: Alignment.center,
                  decoration: today
                      ? BoxDecoration(shape: BoxShape.circle, color: accent)
                      : null,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('$n',
                          style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight: today || holiday != null
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: today
                                  ? AppTheme.foregroundOn(accent)
                                  : red
                                      ? context.dangerColor
                                      : context.textPrimary)))),
              SizedBox(
                  height: 9,
                  child: Center(
                      child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: marked ? accent : Colors.transparent))))
            ]),
          ));
    }

    return AppCard(
        radius: AppTheme.radiusLg,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: S.tr('上月'),
                onPressed: _month.isAfter(_termStart)
                    ? () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1))
                    : null,
                icon: const Icon(Icons.chevron_left)),
            Expanded(
                child: Center(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            S.trArgs('{year} 年 {m} 月', {
                              'year': _month.year,
                              'm': _monthName(_month.month)
                            }),
                            style: const TextStyle(
                                fontSize: AppTheme.fontTitle,
                                fontWeight: FontWeight.w700))))),
            IconButton(
                tooltip: S.tr('下月'),
                onPressed: next.isAfter(_last)
                    ? null
                    : () => setState(() => _month = next),
                icon: const Icon(Icons.chevron_right)),
          ]),
          _weekdayRow(month: true),
          const SizedBox(height: 5),
          for (int start = 1 - offset; start <= count; start += 7)
            Row(children: [
              for (int i = 0; i < 7; i++) Expanded(child: cell(start + i))
            ]),
          if (holidays.isNotEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(holidays.join('    '),
                    style: TextStyle(
                        color: context.dangerColor,
                        fontSize: AppTheme.fontSmall,
                        fontWeight: FontWeight.w600))),
          Divider(color: context.borderColor, height: 14),
          _personalToggle(),
        ]));
  }

  Future<void> _openDay(DateTime date) async {
    final row = _rows[_days(_termStart, date) ~/ 7];
    final epoch = StorageService.accountRevision.value;
    if (_personal && _agenda == null) {
      await _refreshAgenda();
      if (!mounted ||
          epoch != StorageService.accountRevision.value ||
          _termFor(date) != _term ||
          _agenda == null) {
        return;
      }
    }
    final result = await showDialog<int>(
        context: context,
        builder: (ctx) => ActionPanel(
            title: _dateLabel(date),
            caption: [
              if (row.week.isNotEmpty)
                row.vacation
                    ? S.tr(row.week)
                    : S.trArgs('第 {n} 周', {'n': row.week}),
              if (row.holidayCol == date.weekday - 1) S.tr(row.holidayName!)
            ].join(' · '),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_personal)
                    ValueListenableBuilder<int>(
                        valueListenable: StorageService.accountRevision,
                        builder: (_, current, child) {
                          if (current != epoch) return const SizedBox.shrink();
                          final lines = _agenda?.day(date) ?? [];
                          return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (lines.isEmpty)
                                  _agenda == null
                                      ? Text(S.tr('正在读取本机日程'))
                                      : AppEmptyState(
                                          variant: EmptyArtVariant.calendar,
                                          title: S.tr('当天暂无可显示的日程'),
                                          compact: true),
                                for (final line in lines)
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 6),
                                      child: Text(line))
                              ]);
                        }),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(ctx, 1),
                      icon: const Icon(Icons.calendar_view_week_outlined),
                      label: Text(S.tr('查看该周课表'), textAlign: TextAlign.center)),
                  TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, 2),
                      icon: const Icon(Icons.add_task),
                      label: Text(S.tr('添加待办'), textAlign: TextAlign.center))
                ])));
    if (!mounted || epoch != StorageService.accountRevision.value) return;
    if (result == 2) await openTodoDraft(context, date: date);
    if (result != 1 || !mounted) return;
    await openCourseWeek(context, date);
    if (mounted) _refreshAgenda();
  }

  List<_CalRow> get _rows => _term == 0 ? _term1 : _term2;

  DateTime get _termStart => _term == 0 ? _term1Start : _term2Start;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final airy = t.isAiry;
    final reminders = _reminders();
    final gap = airy ? 12.0 : AppTheme.gapMd;
    return StyledPageScaffold(
      appBar: AppBar(
        actions: [
          if (_termFor(_today) != null)
            IconButton(
                tooltip: S.tr('回到今天'),
                onPressed: _goToday,
                icon: const Icon(Icons.today_rounded)),
          FeatureTip(FeatureHelp.calendar,
              child: TextButton(
                  onPressed: () {
                    _scroll.jumpTo(0);
                    setState(() => _monthly = !_monthly);
                  },
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 86),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(S.tr(_monthly ? '学期视图' : '月视图')))))),
        ],
        titleSpacing: 6,
        title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(S.tr(_english ? '校历' : '无锡学院校历'),
                style: const TextStyle(fontWeight: FontWeight.bold))),
        backgroundColor: airy ? t.canvas : context.styledBarColor,
        foregroundColor: airy ? t.ink : context.actionColor,
        scrolledUnderElevation: airy ? 0 : null,
        elevation: 0,
      ),
      body: SafeArea(
          top: false,
          child: Padding(
              padding:
                  EdgeInsets.symmetric(horizontal: airy ? 16 : AppTheme.gapLg),
              child: CustomScrollView(controller: _scroll, slivers: [
                SliverToBoxAdapter(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      const SizedBox(height: 12),
                      if (airy)
                        _airyHeader(context, reminders)
                      else ...[
                        _buildSummaryCard(context),
                        const SizedBox(height: 8),
                        Text([...reminders, S.tr('点日期查看课表或加待办')].join(' · ')),
                      ],
                      SizedBox(height: gap),
                      _buildTermSwitch(context),
                      SizedBox(height: gap),
                    ])),
                if (_monthly)
                  SliverToBoxAdapter(child: _monthView(context))
                else
                  _termSliver(context),
                SliverToBoxAdapter(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      if (!_monthly) ...[
                        SizedBox(height: gap),
                        _buildLegend(context),
                        _personalToggle(),
                      ],
                      SizedBox(height: gap),
                      _buildNote(context),
                      const SizedBox(height: 24),
                    ])),
              ]))),
    );
  }

  Widget _airyHeader(BuildContext context, List<String> reminders) {
    final t = context.tokens;
    final week = _currentWeekIndex();
    return AppCard(
        radius: AppTheme.radiusLg,
        clipBehavior: Clip.antiAlias,
        child: CampusCardHeader(
          scene: CampusScene.calendar,
          actions: week == null && reminders.isEmpty
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (week != null)
                    LinearProgressIndicator(
                        semanticsLabel: S.trArgs('第 {n} 周，共 {total} 周',
                            {'n': week, 'total': _teachingWeeks}),
                        value: week / _teachingWeeks,
                        minHeight: 5,
                        color: t.ctaFill,
                        backgroundColor: t.ctaFill.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(4)),
                  if (reminders.isNotEmpty) ...[
                    if (week != null) const SizedBox(height: 7),
                    Text(reminders.join(' · '),
                        style: TextStyle(
                            color: context.textSecondary,
                            fontSize: AppTheme.fontSmall,
                            fontWeight: FontWeight.w500)),
                  ],
                ]),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('2026 – 2027',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: t.actionInk,
                        fontSize: AppTheme.fontSmall))),
            const SizedBox(height: 4),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(_status(),
                    style: TextStyle(
                        fontSize: 22,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: t.ink))),
          ]),
        ));
  }

  /// 顶部概览：学年 + 学期 + 当前周，右侧是本周在教学周里的位置。
  Widget _buildSummaryCard(BuildContext context) {
    final week = _currentWeekIndex();
    final accent = _calendarAccent;

    return AppCard(
      radius: AppTheme.radiusMd,
      padding: const EdgeInsets.all(AppTheme.gapLg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.iconTintBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
            child: Icon(Icons.calendar_month_rounded,
                size: 22, color: context.actionColor),
          ),
          const SizedBox(width: AppTheme.gapMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.tr('2026 - 2027 学年'),
                  style: TextStyle(
                    fontSize: AppTheme.fontTitle,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTheme.gapXs),
                Text(
                  '${S.tr(_termNames[_term])} · ${_status()}',
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary,
                  ),
                ),
                if (week != null) ...[
                  const SizedBox(height: AppTheme.gapSm),
                  // 教学周进度：本周在 19 周里的位置，一眼看出学期过了多少。
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.subtleFill,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: (week / _teachingWeeks).clamp(0.0, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (week != null) ...[
            const SizedBox(width: AppTheme.gapMd),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$week',
                  style: TextStyle(
                    fontSize: AppTheme.fontDisplay,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '/ $_teachingWeeks',
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    color: context.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTermSwitch(BuildContext context) {
    final duration = UiPrefs.dur(const Duration(milliseconds: 200));
    final t = context.tokens;
    return Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
            color: context.subtleFill,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
        child: Stack(children: [
          Positioned.fill(
              child: AnimatedAlign(
                  duration: duration,
                  curve: AppTheme.curveStandard,
                  alignment:
                      _term == 0 ? Alignment.centerLeft : Alignment.centerRight,
                  child: FractionallySizedBox(
                      widthFactor: .5,
                      heightFactor: 1,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: context.cardColor,
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSm),
                              border:
                                  Border.all(color: context.borderColor)))))),
          Row(children: [
            for (var i = 0; i < 2; i++)
              Expanded(
                  child: Semantics(
                      button: true,
                      selected: i == _term,
                      child: InkWell(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                          onTap: () => setState(() => _selectTerm(i)),
                          child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 9),
                              constraints: const BoxConstraints(minHeight: 42),
                              alignment: Alignment.center,
                              child: Text(S.tr(_termNames[i]),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: AppTheme.fontBody,
                                      fontWeight: i == _term
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == _term
                                          ? (t.isAiry
                                              ? t.actionInk
                                              : context.textPrimary)
                                          : context.textSecondary))))))
          ])
        ]));
  }

  Widget _termSliver(BuildContext context) {
    final t = context.tokens;
    final today = _today;
    final header = Column(mainAxisSize: MainAxisSize.min, children: [
      _weekdayRow(),
      Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Divider(height: 1, thickness: 1, color: context.borderColor)),
    ]);
    // 学期表每行有九列。仅密集表格限制放大倍数，点日期后可查看完整信息。
    final grid = MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Column(children: [
          for (var i = 0; i < _rows.length; i++)
            _buildWeekRow(context, _rows[i], i, today),
        ]));
    if (!t.isAiry) {
      return SliverToBoxAdapter(
          child: AppCard(
              radius: AppTheme.radiusMd,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.gapSm, vertical: AppTheme.gapMd),
              child: Column(children: [header, grid])));
    }
    // 回到学期末或直接跳到今天时，星期仍和日期列对齐。
    return SliverMainAxisGroup(slivers: [
      PinnedHeaderSliver(
          child: Container(
              decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(t.radiusLg))),
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
              child: header)),
      SliverToBoxAdapter(
          child: Container(
              decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(t.radiusLg))),
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: grid)),
    ]);
  }

  Widget _weekdayRow({bool month = false}) {
    Widget label(String name) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(S.tr(name),
                style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    fontWeight: FontWeight.w500,
                    color: context.textSecondary))));
    return Row(children: [
      if (!month) ...[
        const SizedBox(width: 4),
        SizedBox(width: _monthW, child: label(_english ? 'Mo.' : '月')),
        SizedBox(width: _weekW, child: label(_english ? 'Wk' : '周')),
      ],
      for (final day in '一二三四五六日'.split(''))
        Expanded(child: Center(child: label(day))),
    ]);
  }

  Widget _weekLabel(double width, String name, {bool accent = false}) {
    return SizedBox(
        width: width,
        child: Center(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name,
                    maxLines: 1,
                    style: TextStyle(
                      color: accent ? _calendarAccent : context.textSecondary,
                      fontSize:
                          accent ? AppTheme.fontSmall : AppTheme.fontCaption,
                      fontWeight: accent ? FontWeight.w600 : FontWeight.w500,
                    )))));
  }

  Widget _buildWeekRow(
      BuildContext context, _CalRow row, int rowIndex, DateTime today) {
    final monday = DateUtils.addDaysToDate(_termStart, rowIndex * 7);
    final current = _days(monday, today);
    final selected = current >= 0 && current < 7;
    final accent = _calendarAccent;
    final sunday = DateUtils.addDaysToDate(monday, 6);
    // 一周跨月时以实际日期标出两个月，避免把 12 月 30 日误读成 1 月 30 日。
    final month = monday.month == sunday.month
        ? (_english ? _monthName(monday.month) : row.month)
        : _english
            ? '${_monthName(monday.month)}–${_monthName(sunday.month)}'
            : '${monday.month}→${sunday.month}';
    return Container(
        height: context.tokens.isAiry ? 44 : _rowH,
        decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: context.isDark ? .18 : .08)
                : null,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
        child: Row(children: [
          SizedBox(
              width: 4,
              child: selected
                  ? Center(
                      child: Container(
                          width: 3,
                          height: 18,
                          decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(1.5))))
                  : null),
          _weekLabel(_monthW, month),
          _weekLabel(
              _weekW, row.vacation && _english ? 'Break' : S.tr(row.week),
              accent: true),
          for (int i = 0; i < 7; i++)
            Expanded(
                child: _buildDayCell(context,
                    row: row,
                    colIndex: i,
                    date: DateUtils.addDaysToDate(monday, i),
                    today: today)),
        ]));
  }

  Widget _buildDayCell(
    BuildContext context, {
    required _CalRow row,
    required int colIndex,
    required DateTime date,
    required DateTime today,
  }) {
    final accent = _calendarAccent;
    final holiday = row.holidayCol == colIndex ? row.holidayName : null;
    final isToday = DateUtils.isSameDay(date, today);
    final isRed = row.vacation || colIndex >= 5;
    return _dateButton(date,
        today: isToday,
        holiday: holiday,
        child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: isToday
                  ? BoxDecoration(color: accent, shape: BoxShape.circle)
                  : null,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${row.days[colIndex]}',
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight:
                              isToday ? FontWeight.w700 : FontWeight.w500,
                          color: isToday
                              ? AppTheme.foregroundOn(accent)
                              : isRed
                                  ? context.dangerColor
                                  : context.textPrimary)))),
          if (holiday != null)
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(_english ? S.tr('节') : S.tr(holiday),
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption - 1,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: context.dangerColor))),
        ])));
  }

  /// 颜色图例：说明红色 / 蓝色 / 圆点各代表什么。
  Widget _buildLegend(BuildContext context) {
    final accent = _calendarAccent;
    final red = context.dangerColor;

    Widget block(Color color, {bool circle = false}) => Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: circle ? null : BorderRadius.circular(3),
          ),
        );

    Widget item(Widget mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: AppTheme.gapSm),
            Flexible(
                child: Text(
              S.tr(label),
              style: TextStyle(
                fontSize: AppTheme.fontCaption,
                color: context.textSecondary,
              ),
            )),
          ],
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.gapXs),
      child: Wrap(
        spacing: AppTheme.gapLg,
        runSpacing: AppTheme.gapSm,
        children: [
          item(block(accent), '周次'),
          item(block(red), '周末 / 假期'),
          item(block(accent, circle: true), '今天'),
          item(
            Text(
              S.tr('节'),
              style: TextStyle(
                fontSize: AppTheme.fontCaption - 1,
                fontWeight: FontWeight.w600,
                color: red,
              ),
            ),
            '节假日',
          ),
        ],
      ),
    );
  }

  Widget _buildNote(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.gapMd),
      decoration: BoxDecoration(
        color: context.subtleFill,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            S.tr('报到与开课'),
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              fontWeight: FontWeight.w600,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: AppTheme.gapXs),
          for (var i = 0; i < 2; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.gapXs),
              child: Text(
                S.trArgs('{term}：{note}', {
                  'term': S.tr(_termNames[i]),
                  'note': S.tr(_termNotes[i]),
                }),
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  height: 1.55,
                  color: context.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
