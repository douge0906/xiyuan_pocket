import '../../widgets/feature_tip.dart';
import '../../widgets/action_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/classroom_window.dart';
import '../../services/course_storage.dart';
import '../../services/storage_service.dart';
import 'campus_map_page.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/course_provider.dart';
import '../../services/api_service.dart';
import '../../services/app_locale.dart';
import '../../services/campus/empty_classroom_fetcher.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/loading_overlay.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/state_views.dart';

/// 空教室查询：四项必填（周次 / 星期 / 节次 / 楼号），数据来自正方教务。
///
/// 学期、校区由服务层从真实教务页面上下文自动携带，页面不新增额外必填项。
class EmptyClassroomPage extends ConsumerStatefulWidget {
  const EmptyClassroomPage({super.key});

  @override
  ConsumerState<EmptyClassroomPage> createState() => _EmptyClassroomPageState();
}

class _EmptyClassroomPageState extends ConsumerState<EmptyClassroomPage> {
  static const List<String> _weekdayLabels = [
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  bool _optionsLoading = false;
  EmptyClassroomOptions? _options;
  String? _optionsError;

  final Set<int> _weeks = {};
  final Set<int> _weekdays = {};
  final Set<int> _slots = {};
  String? _buildingValue = '';

  bool _querying = false;
  int _seconds = 0;
  Timer? _timer;
  int _requestSeq = 0;

  List<Map<String, dynamic>> _rooms = [];
  int _total = 0;
  DateTime? _updatedAt;
  String? _queryError;
  bool _hasQueried = false;

  static const List<({int index, String period, String time})>
      _fallbackSections = [
    (index: 1, period: '上午', time: '08:00-08:45'),
    (index: 2, period: '上午', time: '08:55-09:40'),
    (index: 3, period: '上午', time: '10:10-10:55'),
    (index: 4, period: '上午', time: '11:05-11:50'),
    (index: 5, period: '下午', time: '13:45-14:30'),
    (index: 6, period: '下午', time: '14:40-15:25'),
    (index: 7, period: '下午', time: '15:55-16:40'),
    (index: 8, period: '下午', time: '16:50-17:35'),
    (index: 9, period: '晚上', time: '18:45-19:30'),
    (index: 10, period: '晚上', time: '19:40-20:25'),
    (index: 11, period: '晚上', time: '20:35-21:20'),
  ];

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_resetOwner);
    _loadStars();
    final currentWeek = ref.read(courseProvider).currentWeek;
    _weeks.add(currentWeek >= 1 && currentWeek <= 19 ? currentWeek : 1);
    _weekdays.add(DateTime.now().weekday);
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_resetOwner);
    _timer?.cancel();
    super.dispose();
  }

  final _stars = <String>[];
  int _epoch = 0;
  bool _quickBusy = false;
  void _resetOwner() {
    _epoch++;
    _cancelPendingQuery();
    setState(() {
      _options = null;
      _optionsError = null;
      _optionsLoading = false;
      _quickBusy = false;
      _buildingValue = '';
      _stars.clear();
      _resetResultFields();
    });
    _loadStars();
  }

  String _starKey(SharedPreferences p) =>
      StorageService.scopedKey(p, 'classroom_stars_v1');
  Future<void> _loadStars() async {
    final epoch = _epoch;
    final p = await SharedPreferences.getInstance();
    if (!mounted || epoch != _epoch) return;
    setState(() => _stars.addAll(p.getStringList(_starKey(p)) ?? []));
  }

  Future<void> _star(String name) async {
    final epoch = _epoch;
    final p = await SharedPreferences.getInstance();
    if (!mounted || epoch != _epoch) return;
    setState(() {
      if (!_stars.remove(name)) _stars.insert(0, name);
    });
    await p.setStringList(_starKey(p), _stars.toList());
  }

  Future<void> _chooseStar(String star) async {
    final seq = _requestSeq, epoch = _epoch;
    await _ensureOptions();
    if (!mounted || epoch != _epoch || seq != _requestSeq) return;
    final choices = _options?.buildings.where((b) => b.value.isNotEmpty) ?? [];
    final building = CampusMapPage.teachingBuilding(star);
    final exact = choices.where((v) => v.label == star || v.value == star);
    final matches = exact.isNotEmpty
        ? exact
        : choices.where((v) =>
            building != null &&
            CampusMapPage.teachingBuilding(v.label) == building);
    if (matches.length != 1) {
      _toast('无法确定该楼号，请从楼号列表选择');
      return;
    }
    setState(() {
      _buildingValue = matches.single.value;
      _resetResultFields();
    });
    if (_slots.isEmpty) {
      await _quick(1);
    } else {
      await _query(optionsRead: true);
    }
  }

  Future<void> _quick(int count) async {
    if (_quickBusy || _querying || _optionsLoading) return;
    final epoch = _epoch, seq = _requestSeq;
    setState(() => _quickBusy = true);
    try {
      await _ensureOptions();
      if (!mounted || epoch != _epoch || seq != _requestSeq) return;
      final now = DateTime.now();
      final state = ref.read(courseProvider);
      final week = CourseStorage.scheduledWeek(now, state.semesterStart);
      if (state.loading || week < 1 || week > (_options?.weekMax ?? 19)) {
        _toast('请先确认当前学期，或手动选择周次');
        return;
      }
      final picked = ClassroomWindow.select(_sections, now, count);
      if (picked.isEmpty) {
        _toast(count == 1 ? '今天已无后续节次，可手动选择其他日期' : '当前时段不足 $count 节，请调整节次');
        return;
      }
      setState(() {
        _weeks
          ..clear()
          ..add(week);
        _weekdays
          ..clear()
          ..add(now.weekday);
        _slots
          ..clear()
          ..addAll(picked);
        _resetResultFields();
      });
      await _query(optionsRead: true);
    } finally {
      if (mounted && epoch == _epoch) setState(() => _quickBusy = false);
    }
  }

  String? get _span {
    if (_weeks.length != 1 || _weekdays.length != 1) return null;
    final now = _updatedAt ?? DateTime.now();
    return ClassroomWindow.describe(_sections, _slots,
        today: _weeks.single == ref.read(courseProvider).currentWeek &&
                _weekdays.single == now.weekday
            ? now
            : null);
  }

  /// 选项只在用户真正点击查询后加载；进入页面不主动登录或拉取教务。
  Future<void> _ensureOptions({bool forceRefresh = false}) async {
    final epoch = _epoch;
    if (_optionsLoading) return;
    if (!forceRefresh && _options != null) return;
    setState(() {
      _optionsLoading = true;
      _optionsError = null;
    });
    try {
      final resp = await ApiService.fetchEmptyClassroomOptions(
        forceRefresh: forceRefresh,
      );
      final data = Map<String, dynamic>.from(resp['data'] as Map? ?? const {});
      final options = EmptyClassroomOptions.fromJson(data);
      if (!mounted || epoch != _epoch) return;

      final currentWeek = ref.read(courseProvider).currentWeek;
      final week =
          currentWeek >= 1 && currentWeek <= options.weekMax ? currentWeek : 1;
      final maxSlot =
          options.sections.isEmpty ? 0 : options.sections.last.index;
      setState(() {
        _options = options;
        // 真实上限回来后，把选项加载前多选的周次/节次裁掉；否则会提交
        // 教务不存在的周次或节次，表现为“筛选条件明明选了却查不到”。
        _weeks.removeWhere((w) => w < 1 || w > options.weekMax);
        if (_weeks.isEmpty) _weeks.add(week);
        if (maxSlot > 0) {
          _slots.removeWhere((s) => s < 1 || s > maxSlot);
        }
        if (_weekdays.isEmpty) _weekdays.add(DateTime.now().weekday);
      });
    } catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _optionsError = _friendlyError(e));
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _optionsLoading = false);
    }
  }

  Future<void> _retryOptions() async {
    await _ensureOptions(forceRefresh: true);
    if (mounted && _options != null) {
      _toast(S.tr('楼号与节次已更新'));
    }
  }

  void _startTimer() {
    _seconds = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// 让正在返回的旧查询失效；筛选项一变就必须调用，否则旧条件的结果
  /// 仍可能覆盖界面上的新条件。
  void _cancelPendingQuery() {
    _requestSeq++;
    _stopTimer();
    _querying = false;
  }

  void _resetResultFields() {
    _rooms = [];
    _total = 0;
    _updatedAt = null;
    _queryError = null;
    _hasQueried = false;
  }

  String? _validateMissing() {
    if (_weeks.isEmpty) return S.tr('请选择周次');
    if (_weekdays.isEmpty) return S.tr('请选择星期');
    if (_slots.isEmpty) return S.tr('请选择节次');
    if (_buildingValue == null) return S.tr('请选择楼号');
    return null;
  }

  Future<void> _query({bool optionsRead = false}) async {
    if (_optionsLoading || (_quickBusy && !optionsRead)) return;
    final missing = _validateMissing();
    if (missing != null) {
      _toast(missing);
      return;
    }
    if (_querying) return;

    // 条件在发起查询时快照，避免 await 期间用户改筛选后提交错位参数。
    final qWeeks = _sorted(_weeks);
    final qWeekdays = _sorted(_weekdays);
    final qSlots = _sorted(_slots);
    final qBuilding = _buildingValue!;
    final seq = ++_requestSeq;
    setState(() {
      _querying = true;
      _queryError = null;
      _rooms = [];
      _total = 0;
      _updatedAt = null;
      _hasQueried = true;
    });
    _startTimer();

    try {
      if (!optionsRead) await _ensureOptions();
      if (seq != _requestSeq || !mounted) return;
      if (qWeeks.any((w) => !_weeks.contains(w)) ||
          qSlots.any((n) => !_sections.any((s) => s.index == n))) {
        setState(() => _queryError = '教务提供的周次或节次有变化，请确认后重新查询');
        return;
      }
      final resp = await ApiService.fetchEmptyClassrooms(
        weeks: qWeeks,
        weekdays: qWeekdays,
        slots: qSlots,
        buildingValue: qBuilding,
        options: _options,
      );
      if (seq != _requestSeq || !mounted) return;
      final data = Map<String, dynamic>.from(resp['data'] as Map? ?? const {});
      final rawRooms = (data['rooms'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        _rooms = rawRooms;
        _total = data['total'] is int ? data['total'] as int : rawRooms.length;
        _updatedAt = DateTime.now();
      });
    } catch (e) {
      if (seq != _requestSeq || !mounted) return;
      setState(() => _queryError = _friendlyError(e));
    } finally {
      if (seq == _requestSeq) {
        _stopTimer();
        if (mounted) setState(() => _querying = false);
      }
    }
  }

  Future<void> _retryQuery() => _query();

  Future<void> _refresh() => _query();

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _friendlyError(Object e) =>
      e.toString().replaceFirst('Exception: ', '').trim().isEmpty
          ? S.tr('查询失败，请稍后重试')
          : e.toString().replaceFirst('Exception: ', '').trim();

  List<int> _sorted(Set<int> values) => values.toList()..sort();

  String _weekSummary() {
    if (_weeks.isEmpty) return S.tr('请选择周次');
    final list = _sorted(_weeks);
    final consecutive =
        list.length > 1 && list.last - list.first == list.length - 1;
    return consecutive
        ? S.trArgs('第 {a}-{b} 周', {'a': list.first, 'b': list.last})
        : S.trArgs('第 {w} 周', {'w': list.join(S.tr('、'))});
  }

  String _weekdaySummary() {
    if (_weekdays.isEmpty) return S.tr('请选择星期');
    return _sorted(_weekdays)
        .map((d) => S.tr(_weekdayLabels[d - 1]))
        .join(S.tr('、'));
  }

  String _slotSummary() {
    if (_slots.isEmpty) return S.tr('请选择节次');
    final list = _sorted(_slots);
    final consecutive =
        list.length > 1 && list.last - list.first == list.length - 1;
    return consecutive
        ? S.trArgs('第 {a}-{b} 节', {'a': list.first, 'b': list.last})
        : S.trArgs('第 {w} 节', {'w': list.join(S.tr('、'))});
  }

  String _buildingLabel(String? value) {
    if (_options == null) {
      return _optionsLoading ? S.tr('正在读取楼号…') : S.tr('全部（点击选楼）');
    }
    if (value == null) return S.tr('请选择楼号');
    if (value.isEmpty) return S.tr('全部');
    for (final b in _options?.buildings ?? const <EmptyClassroomBuilding>[]) {
      if (b.value == value) return b.label;
    }
    return value;
  }

  Future<void> _pickWeeks() async {
    final weekMax = _options?.weekMax ?? 19;
    final picked = await _openMultiPicker(
      title: S.tr('选择周次'),
      initial: _weeks,
      items: [
        for (var i = 1; i <= weekMax; i++)
          (value: i, label: S.trArgs('第 {n} 周', {'n': i}), sub: null),
      ],
      quickLabel: S.tr('仅本周'),
      onQuick: () => {ref.read(courseProvider).currentWeek},
    );
    if (picked == null || !mounted) return;
    _cancelPendingQuery();
    setState(() {
      _weeks
        ..clear()
        ..addAll(picked);
      _resetResultFields();
    });
  }

  Future<void> _pickWeekdays() async {
    final picked = await _openMultiPicker(
      title: S.tr('选择星期'),
      initial: _weekdays,
      items: [
        for (var i = 1; i <= 7; i++)
          (value: i, label: S.tr(_weekdayLabels[i - 1]), sub: null),
      ],
      quickLabel: S.tr('今天'),
      onQuick: () => {DateTime.now().weekday},
    );
    if (picked == null || !mounted) return;
    _cancelPendingQuery();
    setState(() {
      _weekdays
        ..clear()
        ..addAll(picked);
      _resetResultFields();
    });
  }

  List<EmptyClassroomSection> get _sections =>
      (_options?.sections.isNotEmpty ?? false)
          ? _options!.sections
          : [
              for (final s in _fallbackSections)
                EmptyClassroomSection(
                    index: s.index, period: s.period, time: s.time),
            ];

  Future<void> _pickSlots() async {
    final picked = await _openSectionPicker(
      initial: _slots,
      sections: _sections,
    );
    if (picked == null || !mounted) return;
    _cancelPendingQuery();
    setState(() {
      _slots
        ..clear()
        ..addAll(picked);
      _resetResultFields();
    });
  }

  Future<void> _pickBuilding() async {
    if (_options == null) await _ensureOptions();
    if (!mounted) return;
    final options = _options;
    if (options == null) {
      _toast(
          _optionsLoading ? S.tr('正在读取楼号清单，请稍候') : S.tr('楼号清单尚未加载，当前按全部楼号查询'));
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => _BuildingPickerDialog(
        buildings: options.buildings,
        initialValue: _buildingValue ?? '',
      ),
    );
    if (picked == null || !mounted) return;
    _cancelPendingQuery();
    setState(() {
      _buildingValue = picked;
      _resetResultFields();
    });
  }

  Future<Set<int>?> _openMultiPicker({
    required String title,
    required Set<int> initial,
    required List<({int value, String label, String? sub})> items,
    String? quickLabel,
    Set<int> Function()? onQuick,
  }) {
    return showDialog<Set<int>>(
      context: context,
      builder: (ctx) => _MultiPickerDialog(
        title: title,
        initial: initial,
        items: items,
        quickLabel: quickLabel,
        onQuick: onQuick,
      ),
    );
  }

  Future<Set<int>?> _openSectionPicker({
    required Set<int> initial,
    required List<EmptyClassroomSection> sections,
  }) {
    return showDialog<Set<int>>(
      context: context,
      builder: (ctx) => _SectionPickerDialog(
        initial: initial,
        sections: sections,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(title: Text(S.tr('空教室查询'))),
      body: Stack(
        children: [
          _buildBody(),
          if (_querying)
            LoadingOverlay(seconds: _seconds, message: S.tr('正在查询空闲教室…')),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final options = _options;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          AppCard(
            radius: AppTheme.radiusLg,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                   Expanded(child: Text(
                     options == null ? '查询条件' : '${options.semesterLabel} · ${options.campusLabel}',
                     style: TextStyle(fontSize: AppTheme.fontSmall, color: context.textSecondary),
                   )),
                   const SizedBox(width: 6),
                   FeatureTip(FeatureHelp.classroom, child: TextButton.icon(
                     style: TextButton.styleFrom(
                       minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 8),
                       backgroundColor: context.actionColor.withValues(alpha: .07),
                       foregroundColor: context.actionColor,
                       tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                     ),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: Text(_quickBusy?'查询中…':'快速查询'),
                    onPressed: _quickBusy || _optionsLoading || _querying ? null : () async {
                      final choice = await pickAction(context, '快速查询', [
                        panelItem('当前或下节', Icons.schedule_outlined, id:'1'),
                        panelItem('连续两节', Icons.looks_two_outlined, id:'2'),
                        panelItem('连续三节', Icons.looks_3_outlined, id:'3'),
                      ],caption:'按今天和所选楼号查询，课间从下一节算起。');
                      if(mounted && choice!=null) await _quick(int.parse(choice));
                    },
                  )),
                 ]),
                 const SizedBox(height: 6),
                 if (_optionsLoading) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.actionColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.tr('正在读取楼号与节次…'),
                          style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_optionsError != null) ...[
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: AppTheme.danger.withValues(alpha: 0.08),
                      borderRadius: AppTheme.radiusSmAll,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            S.trArgs('楼号/节次读取失败：{e}；仍可按全部楼号查询',
                                {'e': _optionsError}),
                            style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: AppTheme.danger,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _optionsLoading ? null : _retryOptions,
                          child: Text(S.tr('重试')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_stars.isNotEmpty)
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                    for (final star in _stars)
                      Padding(padding: const EdgeInsets.only(right: 6), child: InputChip(
                           visualDensity: VisualDensity.compact,
                           avatar: const Icon(Icons.star_rounded, size: 16),
                          label: Text(star),
                          onDeleted: () => _star(star),
                          onPressed: _quickBusy || _optionsLoading || _querying
                              ? null
                              : () => _chooseStar(star)))
                  ])),
                _filterRow(
                  title: S.tr('周次'),
                  summary: _weekSummary(),
                  onTap: _pickWeeks,
                ),
                _filterRow(
                  title: S.tr('星期'),
                  summary: _weekdaySummary(),
                  onTap: _pickWeekdays,
                ),
                _filterRow(
                  title: S.tr('节次'),
                  summary: _slotSummary(),
                  onTap: _pickSlots,
                ),
                _filterRow(
                  title: S.tr('楼号'),
                  summary: _buildingLabel(_buildingValue),
                  onTap: _pickBuilding,
                  enabled: !_optionsLoading,
                  loading: _optionsLoading,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _querying || _optionsLoading || _quickBusy
                        ? null
                        : _query,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: AppTheme.onPrimaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: AppTheme.radiusMdAll,
                      ),
                    ),
                    child: Text(
                      S.tr('查询空教室'),
                      style: const TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_queryError != null)
            ErrorState(message: _queryError!, onRetry: _retryQuery),
          if (_queryError == null && _rooms.isEmpty && !_querying)
            _buildPlaceholder(),
          if (_rooms.isNotEmpty) ...[
            _resultSummary(),
            const SizedBox(height: 12),
            ..._buildGroupedResults(),
          ],
          const SizedBox(height: 12),
          Text(
            S.tr('数据来自教务，临时调课或占用请以实际情况为准。'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.fontCaption,
              color: context.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final artColor = isDark ? const Color(0xFF7A7A7A) : const Color(0xFFB4BAC4);
    final title = _hasQueried ? S.tr('这个时段没有空闲教室') : S.tr('选择条件后查询空闲教室');

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyArt(
              variant: EmptyArtVariant.classroom,
              color: artColor,
              size: 96,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontTitle,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
                height: 1.5,
                color: artColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterRow({
    required String title,
    required String summary,
    required VoidCallback onTap,
    bool enabled = true,
    bool loading = false,
  }) {
    final empty = summary.startsWith('请选择') ||
        summary.startsWith('全部（') ||
        summary == '正在读取楼号…';
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: AppTheme.radiusMdAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 60,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: FontWeight.w500,
                  color: context.textPrimary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                summary,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  color: enabled
                      ? (empty ? context.textTertiary : context.textSecondary)
                      : context.textTertiary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (loading)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.actionColor,
                ),
              )
            else
              Icon(Icons.chevron_right_rounded,
                  size: 20, color: context.textTertiary),
          ],
        ),
      ),
    );
  }

  Widget _resultSummary() {
    final updated = _updatedAt;
    final time = updated == null
        ? ''
        : '${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';
    final limited = _rooms.length < _total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              S.trArgs('共 {n} 间', {'n': _total}),
              style: TextStyle(
                fontSize: AppTheme.fontTitle,
                fontWeight: FontWeight.w600,
                color: context.textPrimary,
              ),
            ),
            if (time.isNotEmpty)
              Text(
                S.trArgs('更新于 {t}', {'t': time}),
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  color: context.textTertiary,
                ),
              ),
          ],
        ),
        if (_span case final span?)
          Text(span,
              style: TextStyle(
                  color: context.actionColor, fontWeight: FontWeight.w600)),
        if (limited) ...[
          const SizedBox(height: 4),
          Text(
            S.trArgs('当前显示 {shown} 间，还有 {rest} 间未展示；请缩小周次/节次/楼号条件后重试。',
                {'shown': _rooms.length, 'rest': _total - _rooms.length}),
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              color: context.textTertiary,
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildGroupedResults() {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final room in _rooms) {
      final building =
          '${room['building'] ?? room['buildingCode'] ?? S.tr('其他')}';
      grouped.putIfAbsent(building, () => []).add(room);
    }

    return [
      for (final entry in [
        ...grouped.entries.where((e) => _stars.contains(e.key)),
        ...grouped.entries.where((e) => !_stars.contains(e.key))
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            radius: AppTheme.radiusLg,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(
                    S.trArgs(
                        '{b}（{n}）', {'b': entry.key, 'n': entry.value.length}),
                    style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary,
                    ),
                  )),
                  if (CampusMapPage.teachingBuilding(entry.key)
                      case final building?)
                    IconButton(
                        tooltip: '地图查看',
                        icon: const Icon(Icons.map_outlined),
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    CampusMapPage(initialBuilding: building)))),
                  IconButton(
                      tooltip:
                          _stars.contains(entry.key) ? '取消常用' : '设为常用，结果优先显示',
                      icon: Icon(_stars.contains(entry.key)
                          ? Icons.star_rounded
                          : Icons.star_border_rounded),
                      onPressed: () => _star(entry.key))
                ]),
                for (var i = 0; i < entry.value.length; i++) ...[
                  _roomCard(entry.value[i]),
                  if (i != entry.value.length - 1)
                    Divider(height: 1, color: context.borderColor),
                ],
              ],
            ),
          ),
        ),
    ];
  }

  Widget _roomCard(Map<String, dynamic> room) {
    final name = '${room['name'] ?? ''}';
    final code = '${room['code'] ?? ''}';
    final floor = '${room['floor'] ?? ''}';
    final category = '${room['category'] ?? ''}';
    final seats = room['seats'];
    final examSeats = room['examSeats'];
    final meta = <String>[
      if (code.isNotEmpty) code,
      if (floor.isNotEmpty) S.trArgs('{f} 层', {'f': floor}),
      if (category.isNotEmpty) category,
      if (seats is int) S.trArgs('{n} 座', {'n': seats}),
      if (examSeats is int) S.trArgs('考试座 {n}', {'n': examSeats}),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name.isEmpty ? code : name,
            style: TextStyle(
              fontSize: AppTheme.fontBody,
              fontWeight: FontWeight.w600,
              color: context.textPrimary,
            ),
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              meta.join(' · '),
              style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MultiPickerDialog extends StatefulWidget {
  const _MultiPickerDialog({
    required this.title,
    required this.initial,
    required this.items,
    this.quickLabel,
    this.onQuick,
  });

  final String title;
  final Set<int> initial;
  final List<({int value, String label, String? sub})> items;
  final String? quickLabel;
  final Set<int> Function()? onQuick;

  @override
  State<_MultiPickerDialog> createState() => _MultiPickerDialogState();
}

class _MultiPickerDialogState extends State<_MultiPickerDialog> {
  late final Set<int> _draft = Set<int>.of(widget.initial);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(
        borderRadius: AppTheme.radiusLgAll,
        side: BorderSide(color: context.borderColor),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: S.tr('关闭'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.textTertiary),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in widget.items)
                      ChoiceChip(
                        label: Text(item.label),
                        selected: _draft.contains(item.value),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() {
                          if (!_draft.add(item.value)) {
                            _draft.remove(item.value);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  if (widget.quickLabel != null && widget.onQuick != null)
                    TextButton(
                      onPressed: () => setState(() => _draft
                        ..clear()
                        ..addAll(widget.onQuick!())),
                      child: Text(widget.quickLabel!),
                    ),
                  TextButton(
                    onPressed: () => setState(_draft.clear),
                    child: Text(S.tr('清空')),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_draft),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: AppTheme.onPrimaryColor,
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppTheme.radiusMdAll,
                      ),
                    ),
                    child: Text(S.tr('确定')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionPickerDialog extends StatefulWidget {
  const _SectionPickerDialog({
    required this.initial,
    required this.sections,
  });

  final Set<int> initial;
  final List<EmptyClassroomSection> sections;

  @override
  State<_SectionPickerDialog> createState() => _SectionPickerDialogState();
}

class _SectionPickerDialogState extends State<_SectionPickerDialog> {
  late final Set<int> _draft = Set<int>.of(widget.initial);

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<EmptyClassroomSection>>{};
    for (final s in widget.sections) {
      groups
          .putIfAbsent(S.tr(s.period.isEmpty ? '节次' : s.period), () => [])
          .add(s);
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(
        borderRadius: AppTheme.radiusLgAll,
        side: BorderSide(color: context.borderColor),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      S.tr('选择节次'),
                      style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: S.tr('关闭'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.textTertiary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final entry in groups.entries)
                    TextButton(
                      onPressed: () => setState(
                          () => _draft.addAll(entry.value.map((e) => e.index))),
                      child: Text(S.trArgs('全选{k}', {'k': entry.key})),
                    ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in groups.entries) ...[
                      Text(
                        entry.key,
                        style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in entry.value)
                            ChoiceChip(
                              label: Text('${s.label} ${s.time}'),
                              selected: _draft.contains(s.index),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setState(() {
                                if (!_draft.add(s.index)) {
                                  _draft.remove(s.index);
                                }
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(_draft.clear),
                    child: Text(S.tr('清空')),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_draft),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: AppTheme.onPrimaryColor,
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppTheme.radiusMdAll,
                      ),
                    ),
                    child: Text(S.tr('确定')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BuildingPickerDialog extends StatefulWidget {
  const _BuildingPickerDialog({
    required this.buildings,
    required this.initialValue,
  });

  final List<EmptyClassroomBuilding> buildings;
  final String initialValue;

  @override
  State<_BuildingPickerDialog> createState() => _BuildingPickerDialogState();
}

class _BuildingPickerDialogState extends State<_BuildingPickerDialog> {
  late String _value = widget.initialValue;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyword = _search.text.trim().toLowerCase();
    final filtered = widget.buildings.where((b) {
      if (keyword.isEmpty) return true;
      return b.label.toLowerCase().contains(keyword) ||
          b.value.toLowerCase().contains(keyword);
    }).toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(
        borderRadius: AppTheme.radiusLgAll,
        side: BorderSide(color: context.borderColor),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      S.tr('选择楼号'),
                      style: TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: S.tr('关闭'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.textTertiary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: S.tr('按名称或编码搜索'),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: AppTheme.radiusMdAll,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: filtered.length,
                itemBuilder: (ctx, i) {
                  final b = filtered[i];
                  return RadioListTile<String>(
                    title: Text(b.label),
                    value: b.value,
                    groupValue: _value,
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _value = v);
                      Navigator.of(context).pop(v);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
