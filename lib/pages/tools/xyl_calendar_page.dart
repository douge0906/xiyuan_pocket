import '../../widgets/empty_state_art.dart';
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
///   - 周次 / 寒假 / 暑假：蓝色（info），与官方一致
///   - 今天：蓝色实心圆（沿用 App 日期选择器的圆形高亮语言）
///
/// 2026-12-11：视觉层重做。数据、学期判定、当前周判定全部不变，只做三件事：
///   1) 把写死的颜色/字号/间距换成 `AppTheme` 与 `context` 语义令牌；
///   2) 顶部概览卡改成「学年 + 学期 + 当前周 + 进度」的一行信息；
///   3) 学期切换换成带滑块的 segmented，表格当前周加左侧竖条，图例换真色块。
class XylCalendarPage extends StatefulWidget {
  const XylCalendarPage({super.key, this.monthly = false});
  final bool monthly;

  @override
  State<XylCalendarPage> createState() => _XylCalendarPageState();
}

/// 一行 = 一周。month 仅在该月第一行填字，其余留空（与官方校历合并单元格一致）。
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

class _XylCalendarPageState extends State<XylCalendarPage> {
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
    _term = _resolveDefaultTerm();
    _selectTerm(_term);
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
    StorageService.accountRevision.removeListener(_refreshAgenda);
    ExamStorage.revision.removeListener(_refreshAgenda);
    todoChanges.removeListener(_refreshAgenda);
    super.dispose();
  }

  Future<void> _refreshAgenda() async {
    final seq = ++_seq;
    if (_agenda != null) setState(() => _agenda = null);
    final a = await StudyAgenda.load();
    if (mounted && seq == _seq) setState(() => _agenda = a);
  }

  DateTime get _last =>
      DateUtils.addDaysToDate(_termStart, 7 * _rows.length - 1);
  void _selectTerm(int term) {
    _term = term;
    final today = DateUtils.dateOnly(DateTime.now());
    final initial = today.isBefore(_termStart) || today.isAfter(_last)
        ? DateUtils.addDaysToDate(_termStart, 6)
        : today;
    _month = DateTime(initial.year, initial.month);
  }

  Widget _monthView(BuildContext context) {
    final next = DateTime(_month.year, _month.month + 1);
    final offset = _month.weekday - 1;
    final count = DateUtils.getDaysInMonth(_month.year, _month.month);
    Widget cell(int n) {
      if (n < 1 || n > count) return const SizedBox.shrink();
      final date = DateTime(_month.year, _month.month, n);
      if (date.isBefore(_termStart) || date.isAfter(_last)) {
        return const SizedBox.shrink();
      }
      final row = _rows[date.difference(_termStart).inDays ~/ 7];
      final holiday =
          row.holidayCol == date.weekday - 1 ? row.holidayName : null;
      final marked = _personal && (_agenda?.day(date).isNotEmpty ?? false);
      final today = DateUtils.isSameDay(date, DateTime.now());
      return Semantics(
          button: true,
          label: '${date.month} 月 $n 日 ${holiday ?? ''} ${marked ? '有日程' : ''}',
          child: InkWell(
              onTap: () => _openDay(date),
              child: Container(
                  decoration: BoxDecoration(
                      color: today
                          ? context.actionColor.withValues(alpha: .12)
                          : null,
                      borderRadius:
                          BorderRadius.circular(context.tokens.radiusMd)),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Column(children: [
                    FittedBox(
                        child: Text(holiday ?? '$n',
                            style: TextStyle(
                                fontWeight:
                                    today ? FontWeight.w800 : FontWeight.w500,
                                color: row.vacation ||
                                        date.weekday > 5 ||
                                        holiday != null
                                    ? context.dangerColor
                                    : context.textPrimary))),
                    const SizedBox(height: 4),
                    Container(
                        height: 5,
                        width: 5,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: marked
                                ? context.infoColor
                                : Colors.transparent))
                  ]))));
    }

    return AppCard(
        radius: AppTheme.radiusLg,
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: '上月',
                onPressed: _month.isAfter(_termStart)
                    ? () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1))
                    : null,
                icon: const Icon(Icons.chevron_left)),
            Expanded(
                child: Center(
                    child: FittedBox(
                        child: Text('${_month.year} 年 ${_month.month} 月',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700))))),
            IconButton(
                tooltip: '下月',
                onPressed: next.isAfter(_last)
                    ? null
                    : () => setState(() => _month = next),
                icon: const Icon(Icons.chevron_right)),
          ]),
          Row(children: [
            for (final d in '一二三四五六日'.split(''))
              Expanded(
                  child: Center(
                      child: Text(d,
                          style: TextStyle(color: context.textSecondary))))
          ]),
          for (int start = 1 - offset; start <= count; start += 7)
            Row(children: [
              for (int i = 0; i < 7; i++) Expanded(child: cell(start + i))
            ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('个人日程'),
              subtitle: Text(_agenda == null
                  ? '正在读取本机日程'
                  : _agenda!.unavailable.isEmpty
                      ? '圆点表示当天有课程、考试或未完成待办'
                      : '${_agenda!.unavailable.join('、')}暂不可用'),
              value: _personal,
              onChanged: (v) => setState(() => _personal = v)),
        ]));
  }

  Future<void> _openDay(DateTime date) async {
    final row = _rows[date.difference(_termStart).inDays ~/ 7];
    final epoch = StorageService.accountRevision.value;
    if (_personal && _agenda == null) {
      await _refreshAgenda();
      if (!mounted || epoch != StorageService.accountRevision.value) return;
    }
    final result = await showDialog<int>(
        context: context,
        builder: (ctx) => ActionPanel(
            title: '${date.month} 月 ${date.day} 日',
            caption: [
              if (row.week.isNotEmpty)
                row.vacation ? row.week : '第 ${row.week} 周',
              if (row.holidayCol == date.weekday - 1) row.holidayName!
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
                                      ? const Text('正在读取本机日程')
                                      : const AppEmptyState(
                                          variant: EmptyArtVariant.calendar,
                                          title: '当天暂无可显示的日程',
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
                      label: const Text('查看该周课表')),
                  TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, 2),
                      icon: const Icon(Icons.add_task),
                      label: const Text('添加待办'))
                ])));
    if (!mounted || epoch != StorageService.accountRevision.value) return;
    if (result == 2) await openTodoDraft(context, date: date);
    if (result != 1 || !mounted) return;
    await openCourseWeek(context, date);
    if (mounted) _refreshAgenda();
  }

  List<_CalRow> get _rows => _term == 0 ? _term1 : _term2;

  DateTime get _termStart => _term == 0 ? _term1Start : _term2Start;

  /// 今天落在哪个学期就默认显示哪个学期，都不在则显示第一学期。
  int _resolveDefaultTerm() {
    final now = DateUtils.dateOnly(DateTime.now());
    for (var i = 0; i < 2; i++) {
      final rows = i == 0 ? _term1 : _term2;
      final start = i == 0 ? _term1Start : _term2Start;
      final end = start.add(Duration(days: rows.length * 7 - 1));
      if (!now.isBefore(start) && !now.isAfter(end)) return i;
    }
    return 0;
  }

  /// 当前教学周（1 起）。今天不在教学周内返回 null。
  int? _currentWeekIndex() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i < _rows.length; i++) {
      final monday = _termStart.add(Duration(days: i * 7));
      final inRow = !today.isBefore(monday) &&
          today.isBefore(monday.add(const Duration(days: 7)));
      if (!inRow) continue;
      final int? w = int.tryParse(_rows[i].week);
      if (w == null) return null; // 假期行
      // 开学前那一周（week 为空）不计周次
      return _rows[i].week.isEmpty ? null : w;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        actions: [
          FeatureTip(FeatureHelp.calendar, child: TextButton(
              onPressed: () => setState(() => _monthly = !_monthly),
              child: Text(_monthly ? '学期视图' : '月视图')))
        ],
        title: Text(S.tr('无锡学院校历'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: context.styledBarColor,
        foregroundColor: context.actionColor,
        elevation: 0, // 2026-10-13：原 0.5 会在顶部多一道浅阴影，与全局 appBarTheme（0）不一致
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTheme.gapLg,
          AppTheme.gapLg,
          AppTheme.gapLg,
          32,
        ),
        children: [
          _buildSummaryCard(context),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Builder(builder: (_) {
                final now = DateUtils.dateOnly(DateTime.now());
                final vacation = _termStart.add(
                    Duration(days: 7 * _rows.indexWhere((r) => r.vacation)));
                final exam =
                    ExamStorage.upcoming(_agenda?.exams ?? [], DateTime.now())
                        .where((e) =>
                            e.daysLeft >= 0 &&
                            now
                                .add(Duration(days: e.daysLeft))
                                .isBefore(vacation) &&
                            !now
                                .add(Duration(days: e.daysLeft))
                                .isBefore(_termStart))
                        .firstOrNull;
                final examWeek = exam == null
                    ? null
                    : CourseStorage.mondayOf(
                            now.add(Duration(days: exam.daysLeft)))
                        .difference(now)
                        .inDays;
                return Text([
                  if (!vacation.isBefore(now))
                    '距${_term == 0 ? '寒' : '暑'}假 ${vacation.difference(now).inDays} 天',
                  if (examWeek != null)
                    examWeek <= 0 ? '本周有考试' : '距最近考试周 $examWeek 天',
                  '点日期查看课表或加待办'
                ].join(' · '));
              })),
          const SizedBox(height: AppTheme.gapMd),
          _buildTermSwitch(context),
          const SizedBox(height: AppTheme.gapMd),
          if (_monthly) _monthView(context) else _buildCalendarTable(context),
          const SizedBox(height: AppTheme.gapMd),
          if (!_monthly) _buildLegend(context),
          const SizedBox(height: AppTheme.gapMd),
          _buildNote(context),
        ],
      ),
    );
  }

  /// 顶部概览：学年 + 学期 + 当前周，右侧是本周在教学周里的位置。
  Widget _buildSummaryCard(BuildContext context) {
    final week = _currentWeekIndex();
    final accent = context.infoColor;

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
                  week != null
                      ? '${S.tr(_termNames[_term])} · ${S.trArgs('第 {n} 周', {
                              'n': week
                            })}'
                      : '${S.tr(_termNames[_term])} · ${DateTime.now().isBefore(_termStart) ? '尚未开始' : DateUtils.dateOnly(DateTime.now()).isAfter(_last) ? '已结束' : DateTime.now().isBefore(_termStart.add(const Duration(days: 7))) ? '报到周' : '假期中'}',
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

  /// 学期切换：滑块式 segmented，滑块跟手移动，避免原来的「突然变色」。
  Widget _buildTermSwitch(BuildContext context) {
    final duration = UiPrefs.dur(const Duration(milliseconds: 200));

    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.subtleFill,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: duration,
            curve: AppTheme.curveStandard,
            alignment:
                _term == 0 ? Alignment.centerLeft : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(color: context.borderColor),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < 2; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selectTerm(i)),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: duration,
                        style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight:
                              _term == i ? FontWeight.w600 : FontWeight.w400,
                          color: _term == i
                              ? context.textPrimary
                              : context.textSecondary,
                        ),
                        child: Text(S.tr(_termNames[i])),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarTable(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusMd,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.gapSm,
        vertical: AppTheme.gapMd,
      ),
      child: Column(
        children: [
          _buildWeekdayHeader(context),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppTheme.gapXs),
            child: Divider(height: 1, thickness: 1, color: context.borderColor),
          ),
          // 大字体模式下用户把系统字号拉到最大时，表格行高固定 36，会溢出。
          // 这里对表格做上限 1.15 的缩放钳制：不影响正文页，只保住表格可读。
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: Column(
              children: [
                for (var i = 0; i < _rows.length; i++)
                  _buildWeekRow(context, _rows[i], i),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.gapXs),
      child: Row(
        children: [
          const SizedBox(width: 4),
          const SizedBox(width: _monthW),
          const SizedBox(width: _weekW),
          for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
            Expanded(
              child: Center(
                child: Text(
                  S.tr(w),
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    fontWeight: FontWeight.w500,
                    color: context.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWeekRow(BuildContext context, _CalRow row, int rowIndex) {
    final accent = context.infoColor;
    final monday = _termStart.add(Duration(days: rowIndex * 7));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    var isCurrentWeek = false;
    for (var i = 0; i < 7; i++) {
      if (_sameDay(monday.add(Duration(days: i)), today)) {
        isCurrentWeek = true;
        break;
      }
    }

    return Container(
      height: _rowH,
      decoration: BoxDecoration(
        color: isCurrentWeek
            ? accent.withValues(alpha: context.isDark ? 0.18 : 0.08)
            : null,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      ),
      child: Row(
        children: [
          // 当前周左侧竖条：整行底色之外再给一个明确的「就是这行」锚点。
          SizedBox(
            width: 4,
            child: isCurrentWeek
                ? Center(
                    child: Container(
                      width: 3,
                      height: 18,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  )
                : null,
          ),
          SizedBox(
            width: _monthW,
            child: Center(
              child: Text(
                S.tr(row.month),
                maxLines: 1,
                style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  fontWeight: FontWeight.w500,
                  color: context.textTertiary,
                ),
              ),
            ),
          ),
          SizedBox(
            width: _weekW,
            child: Center(
              child: Text(
                S.tr(row.week),
                maxLines: 1,
                style: TextStyle(
                  fontSize:
                      row.vacation ? AppTheme.fontCaption : AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
          ),
          for (var i = 0; i < 7; i++)
            Expanded(
              child: _buildDayCell(
                context,
                row: row,
                colIndex: i,
                date: monday.add(Duration(days: i)),
                today: today,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDayCell(
    BuildContext context, {
    required _CalRow row,
    required int colIndex,
    required DateTime date,
    required DateTime today,
  }) {
    final accent = context.infoColor;
    final red = context.dangerColor;

    final isToday = _sameDay(date, today);
    final isRed = row.vacation || colIndex >= 5; // 假期期间 7 天全红（官方同款）
    final isHoliday = row.holidayCol == colIndex;

    final Color numColor =
        isToday ? Colors.white : (isRed ? red : context.textPrimary);

    return InkWell(
        onTap: () => _openDay(date),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: isToday
                    ? BoxDecoration(color: accent, shape: BoxShape.circle)
                    : null,
                child: Text(
                  '${row.days[colIndex]}',
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                    color: numColor,
                  ),
                ),
              ),
              if (isHoliday)
                Text(
                  S.tr(row.holidayName!),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption - 1, // 10，压进 36 行高且仍可读
                    height: 1.0,
                    fontWeight: FontWeight.w600,
                    color: red,
                  ),
                ),
            ],
          ),
        ));
  }

  /// 颜色图例：说明红色 / 蓝色 / 圆点各代表什么。
  Widget _buildLegend(BuildContext context) {
    final accent = context.infoColor;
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
            Text(
              S.tr(label),
              style: TextStyle(
                fontSize: AppTheme.fontCaption,
                color: context.textSecondary,
              ),
            ),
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

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
