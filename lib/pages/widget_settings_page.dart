import '../widgets/widget_opacity.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/course_model.dart';
import '../models/course_table.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../services/widget_prefs.dart';
import '../services/widget_sync_service.dart';
import '../services/widget_sync_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/style_chrome.dart';
import '../widgets/widget_appearance_editor.dart';

import '../widgets/state_views.dart';

/// 桌面小组件 · 今日课表（v1.0.4，2026-11-06 改版）。
///
/// 入口：用户页 → 桌面小组件 → 今日课表。
/// 版式与考试 / 校园卡 / 倒数日三个组件的详情页统一：
/// **顶部当前数据卡 → 立即刷新按钮 → 组件外观 → 该组件独有的设置**。
/// 改动任何一项都立即重新同步，桌面上的小组件随即重绘。
///
/// 与原生侧的约定：这里的设置经 [WidgetPrefs.toJson] 并进同步 JSON，
/// 由 TodayWidgetRenderer.kt 读取应用（字段名改动要两边一起改）。
class WidgetSettingsPage extends StatefulWidget {
  const WidgetSettingsPage({super.key, this.initialSize = 'small'});

  final String initialSize;

  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage>
    with WidgetsBindingObserver {
  List<CourseTable> _tables = const [];
  String _tableId = WidgetPrefs.defTableId;
  String _smallMode = 'time';
  late String _selectedSize;
  String _section = 'content';

  /// 顶部数据卡：今天这个组件会渲染成什么。
  String _headline = '';
  String _detail = '';

  /// 实机预览用的真实数据与外观。
  final _showTomorrow = <String, bool>{};
  bool get _tomorrowEnabled => _showTomorrow[_selectedSize] ?? true;
  List<Course> _todayCourses = const [];
  List<Course> _tomorrowCourses = const [];
  String _previewTheme = 'system';
  Color _previewAccent = AppTheme.primaryColor;
  double _previewFontScale = 1.0;
  final _opacity = <String,int>{};

  /// 精确闹钟权限被拒（Android 12+ 且未授予）→ 显示「去开启」入口。
  bool _exactDenied = false;
  static const _alarmCh = MethodChannel('wxxy/widget_alarm');

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置返回：重新查权限状态（用户可能刚开了）
    if (state == AppLifecycleState.resumed) {
      _checkExactAlarm();
      _pending.then((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 权限入口行：只在 Android 12+ 且未授予时显示。
  Widget _exactAlarmRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
      child: Row(
        children: [
          Icon(Icons.schedule_rounded, size: 17, color: context.actionColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(S.tr('倒计时每分钟刷新需要「闹钟」权限'),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary)),
          ),
          TextButton(
            onPressed: _requestExactAlarm,
            child: Text(S.tr('去开启'),
                style: TextStyle(fontSize: AppTheme.fontSmall)),
          ),
        ],
      ),
    );
  }

  Future<void> _checkExactAlarm() async {
    if (!Platform.isAndroid) return;
    try {
      final ok = await _alarmCh.invokeMethod<bool>('canScheduleExact');
      if (!mounted) return;
      setState(() => _exactDenied = !(ok ?? true));
    } catch (_) {
      // 通道不存在 / 非 Android 12+：不显示入口
    }
  }

  Future<void> _requestExactAlarm() async {
    try {
      await _alarmCh.invokeMethod<bool>('requestExact');
    } catch (_) {}
  }

  // v1.6.7：中号 / 大号**各自独立**的显示开关（此前共用同一组：中号关掉老师，
  // 大号跟着变 —— 用户反馈的 bug）。小号继续用上面那组全局值。
  bool _showTeacherMedium = true;
  bool _showClassroomMedium = true;
  bool _showTimeMedium = true;
  bool _showTeacherLarge = true;
  bool _showClassroomLarge = true;
  bool _showTimeLarge = true;
  bool _loading = true;
  bool _refreshing = false;
  bool _sample = true;
  bool _sampleTomorrow = false;
  Future<void> _pending = Future.value();
  Map<int, String> _slots = const {};
  int _generation = 0;

  Future<void> _syncAppearance() async {
    await WidgetSyncService.syncTodayCourses();
    if (mounted) await _load();
  }

  @override
  void initState() {
    super.initState();
    _selectedSize = widget.initialSize;
    _checkExactAlarm();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final tables = await CourseStorage.loadTables();
    final active = await CourseStorage.activeTable();
    final tableId = await WidgetPrefs.tableId();
    final selected = tables.any((table) => table.id == tableId) ? tableId : '';
    final sm = await WidgetPrefs.smallMode();
    // v1.6.7：中号 / 大号各自一套显示开关
    final tmT = await WidgetPrefs.showTeacherMedium();
    final cm = await WidgetPrefs.showClassroomMedium();
    final tim = await WidgetPrefs.showTimeMedium();
    final tl = await WidgetPrefs.showTeacherLarge();
    final cl = await WidgetPrefs.showClassroomLarge();
    final til = await WidgetPrefs.showTimeLarge();
    final tomorrowOptions = {
      for (final size in ['small', 'medium', 'large'])
        size: await WidgetPrefs.showTomorrow(size),
    };
    final pt = await WidgetPrefs.themeFor('schedule');
    final pa = await WidgetPrefs.accentFor('schedule');
    final pf = await WidgetPrefs.fontScaleFor('schedule');
    final slots =
        WidgetSyncService.slotTimesFrom(await CourseStorage.loadTimeBlocks());
    final today = await _todaySummary(selected);
    if (!mounted || generation != _generation) return;
    setState(() {
      _tables = tables;
      _activeName = active.name;
      _tableId = selected;
      _slots = slots;
      _todayCourses = today.$3;
      _tomorrowCourses = today.$4;
      _smallMode = sm;
      _showTeacherMedium = tmT;
      _showClassroomMedium = cm;
      _showTimeMedium = tim;
      _showTeacherLarge = tl;
      _showClassroomLarge = cl;
      _showTimeLarge = til;
      _showTomorrow.addAll(tomorrowOptions);
      _previewTheme = pt;
      _previewAccent = _hexColor(pa);
      _previewFontScale = pf;
      _headline = today.$1;
      _detail = today.$2;
      _loading = false;
     });
     // 桌面插件尚未就绪时，先显示课表和设置，随后补齐预览背景。
     for (final size in tomorrowOptions.keys) {
       WidgetOpacity.read('schedule_$size').then((value) {
         if (mounted && generation == _generation && !_opacity.containsKey(size)) {
           setState(() => _opacity[size] = value);
         }
       });
     }
  }

  static Color _hexColor(String hex) {
    final h = hex.trim().replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    if (v == null) return AppTheme.primaryColor;
    return Color(0xFF000000 | v);
  }

  /// 「组件现在会显示什么」：与 [WidgetSyncService.syncTodayCourses] 取同一份数据。
  Future<(String, String, List<Course>, List<Course>)> _todaySummary(
      String tableId) async {
    final tables = await CourseStorage.loadTables();
    CourseTable? table;
    for (final t in tables) {
      if (t.id == tableId) {
        table = t;
        break;
      }
    }
    table ??= await CourseStorage.activeTable();
    final rawStart = table.semesterStart ??
        await CourseStorage.loadSemesterStart() ??
        CourseStorage.defaultSemesterStart(DateTime.now());
    final start = CourseStorage.mondayOf(
        DateTime(rawStart.year, rawStart.month, rawStart.day));
    final now = DateTime.now();
    final week = CourseStorage.teachingWeek(now, start);
    final all = table.courses;

    List<Course> forDay(DateTime day) {
      final w = CourseStorage.teachingWeek(day, start);
      return <Course>[
        for (final c in all)
          if (c.occursOn(day.weekday, w)) c,
      ]..sort((a, b) => a.startSlot.compareTo(b.startSlot));
    }

    final list = forDay(now);
    final tomorrow = forDay(DateTime(now.year, now.month, now.day + 1));
    final head =
        list.isEmpty ? S.tr('今天没有课') : S.trArgs('共 {n} 节', {'n': list.length});
    final detail = S.trArgs('第 {n} 教学周', {'n': week});
    return (head, detail, list, tomorrow);
  }

  String _activeName = '';

  /// 改一项设置：**先改本地字段并刷界面**，再落盘、再同步桌面。
  ///
  /// 🔴 这里必须同时改本地字段（[mutate]）—— 早先只写了存储、没动本地字段，
  ///    结果开关/分段按钮点完界面纹丝不动，要**退出重进**才显示新状态
  ///    （用户测出来的 bug）。本地字段与存储必须一起改，界面才不会滞后。
  Future<void> _apply(
      void Function() mutate, Future<void> Function() write) async {
    if (!mounted) return;
    final previous = _tableId;
    _generation++;
    setState(mutate);
    _pending = _pending.then((_) async {
      await write();
      await WidgetSyncService.syncTodayCourses();
      if (mounted && previous != _tableId) await _load();
    }).catchError((Object _) async {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.tr('设置未能保存，请重试'))));
      await _load();
    });
    await _pending;
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        title:
            Text(S.tr('今日课表组件'), style: TextStyle(fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            onPressed: _refreshing || _loading ? null : _refreshNow,
            tooltip: S.tr('立即刷新小组件数据'),
            icon: _refreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const LoadingState()
          : LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 740;
              final preview = _previewSection(context);
              final editor = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _segmented(context,
                      options: const [
                        ('content', '显示内容'),
                        ('style', '外观'),
                        ('source', '课表来源'),
                      ],
                      value: _section,
                      onChanged: (value) => setState(() => _section = value)),
                  const SizedBox(height: 12),
                  if (_section == 'content')
                    _card(children: [
                      if (_selectedSize != 'small')
                        _rowTitle(
                            context,
                            _selectedSize == 'medium'
                                ? '中号 2×2 选项'
                                : '大号 4×2 选项'),
                      if (_selectedSize == 'small') ...[
                        _rowTitle(context, '小号第二行'),
                        const SizedBox(height: 8),
                        _segmented(
                          context,
                          options: const [
                            ('time', '上课时间'),
                            ('countdown', '还有多久'),
                          ],
                          value: _smallMode,
                          onChanged: (v) => _apply(
                            () => _smallMode = v,
                            () => WidgetPrefs.setSmallMode(v),
                          ),
                        ),
                        if (_exactDenied && _smallMode == 'countdown')
                          _exactAlarmRow(context),
                      ] else if (_selectedSize == 'medium') ...[
                        _switchRow(
                            context,
                            '任课老师',
                            _showTeacherMedium,
                            (v) => _apply(() => _showTeacherMedium = v,
                                () => WidgetPrefs.setShowTeacherMedium(v))),
                        _switchRow(
                            context,
                            '上课时间',
                            _showTimeMedium,
                            (v) => _apply(() => _showTimeMedium = v,
                                () => WidgetPrefs.setShowTimeMedium(v))),
                        _switchRow(
                            context,
                            '教室',
                            _showClassroomMedium,
                            (v) => _apply(() => _showClassroomMedium = v,
                                () => WidgetPrefs.setShowClassroomMedium(v))),
                      ] else ...[
                        _switchRow(
                            context,
                            '任课老师',
                            _showTeacherLarge,
                            (v) => _apply(() => _showTeacherLarge = v,
                                () => WidgetPrefs.setShowTeacherLarge(v))),
                        _switchRow(
                            context,
                            '上课时间',
                            _showTimeLarge,
                            (v) => _apply(() => _showTimeLarge = v,
                                () => WidgetPrefs.setShowTimeLarge(v))),
                        _switchRow(
                            context,
                            '教室',
                            _showClassroomLarge,
                            (v) => _apply(() => _showClassroomLarge = v,
                                () => WidgetPrefs.setShowClassroomLarge(v))),
                      ],
                      const SizedBox(height: 4),
                      _switchRow(
                        context,
                        '今日课程结束后显示明日课程',
                        _tomorrowEnabled,
                        (value) {
                          final size = _selectedSize;
                          _apply(() => _showTomorrow[size] = value,
                              () => WidgetPrefs.setShowTomorrow(value, size));
                        },
                        subtitle: '默认开启；没有明日课程时仍显示「今日课程已结束」',
                      ),
                    ])
                  else if (_section == 'style')
                    WidgetAppearanceEditor(
                        kind: 'schedule',
                        opacityKind: 'schedule_$_selectedSize',
                        onOpacityPreview: (v) => setState(() => _opacity[_selectedSize] = v),
                        title: '组件外观',
                        onSync: _syncAppearance)
                  else
                    _card(children: [
                      _rowTitle(context, '显示哪份课表'),
                      const SizedBox(height: 10),
                      _tablePicker(context),
                      const SizedBox(height: 12),
                      Text('$_activeNameForPreview · $_detail · $_headline',
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: context.textSecondary)),
                    ]),
                ],
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  if (wide)
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: preview),
                          const SizedBox(width: 20),
                          Expanded(child: editor),
                        ])
                  else ...[preview, const SizedBox(height: 16), editor],
                ],
              );
            }),
    );
  }

  Widget _previewSection(BuildContext context) {
    final dark = _previewTheme == 'dark' ||
        (_previewTheme == 'system' &&
            Theme.of(context).brightness == Brightness.dark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _segmented(
          context,
          options: const [
            ('small', '小号 2×1'),
            ('medium', '中号 2×2'),
            ('large', '大号 4×2'),
          ],
          value: _selectedSize,
          onChanged: (v) => setState(() => _selectedSize = v),
        ),
        Row(children: [
          Expanded(
              child: Text(S.tr(_sample ? '示例预览，不影响桌面' : '课表预览'),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary,
                      fontWeight: FontWeight.w600))),
          TextButton(
              onPressed: () => setState(() => _sample = !_sample),
              child: Text(S.tr(_sample ? '使用我的课表' : '查看示例'))),
        ]),
        if (_sample) ...[
          _segmented(
            context,
            options: const [('today', '今日示例'), ('tomorrow', '明日示例')],
            value: _sampleTomorrow ? 'tomorrow' : 'today',
            onChanged: (value) =>
                setState(() => _sampleTomorrow = value == 'tomorrow'),
          ),
          const SizedBox(height: 10),
        ],
        Container(
          alignment: Alignment.center,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            color: _previewAccent.withValues(alpha: .09),
            borderRadius: AppTheme.radiusLgAll,
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _widgetPreview(dark),
          ),
        ),
      ],
    );
  }

  String get _activeNameForPreview {
    for (final table in _tables) {
      if (table.id == _tableId) return table.name;
    }
    return _activeName;
  }

  static const _examples = [
    Course(
        id: 'preview1',
        name: '概率统计',
        classroom: '思源楼 201',
        teacher: '陈老师',
        weekday: 1,
        startSlot: 1,
        endSlot: 2,
        colorValue: 0xFFA7CCFA),
    Course(
        id: 'preview2',
        name: '大学英语',
        classroom: '思齐楼 305',
        teacher: '李老师',
        weekday: 1,
        startSlot: 3,
        endSlot: 4,
        colorValue: 0xFF8BD8B8),
    Course(
        id: 'preview3',
        name: '计算机基础',
        classroom: '笃学楼 102',
        teacher: '吴老师',
        weekday: 1,
        startSlot: 5,
        endSlot: 6,
        colorValue: 0xFFBCA9F0),
    Course(
        id: 'preview4',
        name: '大学物理',
        classroom: '敏学楼 203',
        teacher: '王老师',
        weekday: 1,
        startSlot: 7,
        endSlot: 8,
        colorValue: 0xFFF8C47C),
  ];

  String _time(Course course) => WidgetSyncService.timeTextFor(course, _slots);

  int _minute(Course course, {bool end = false}) {
    final times = _time(course).split('-');
    final parts = (end ? times.last : times.first).split(':');
    return int.parse(parts.first) * 60 + int.parse(parts.last);
  }

  int get _now {
    final now = DateTime.now();
    return now.hour * 60 + now.minute;
  }

  ({List<Course> courses, bool tomorrow}) get _previewDay {
    if (_sample) {
      return (
        courses: _sampleTomorrow ? _examples.skip(1).toList() : _examples,
        tomorrow: _sampleTomorrow,
      );
    }
    final now = _now;
    final remaining = _todayCourses
        .where((course) => _minute(course, end: true) > now)
        .toList();
    final tomorrow = _tomorrowEnabled &&
        _todayCourses.isNotEmpty &&
        remaining.isEmpty &&
        _tomorrowCourses.isNotEmpty;
    return (
      courses: tomorrow ? _tomorrowCourses : remaining,
      tomorrow: tomorrow,
    );
  }

  Widget _widgetPreview(bool dark) {
    final bg = dark ? const Color(0xFF1E1E1E) : Colors.white;
    final ink = dark ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937);
    final sub = dark ? const Color(0xFF9CA3AF) : const Color(0xFF667085);
    final scale = _previewFontScale;
    // 与 TodayWidgetRenderer.iconTint 保持一致，所有尺寸都按组件主题提亮过暗的图标。
    final brightness = .299 * _previewAccent.r +
        .587 * _previewAccent.g +
        .114 * _previewAccent.b;
    final tint = dark && brightness < .5
        ? const Color(0xFFE5E7EB)
        : _previewAccent;
    // 窄屏（≤320dp）上不让预览超宽：Center 给的是松约束，这里只是封顶。
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxWidth: _selectedSize == 'large'
              ? 340
              : _selectedSize == 'medium'
                  ? 184
                  : 180),
      child: Container(
        width: double.infinity,
        constraints:
            BoxConstraints(minHeight: _selectedSize == 'small' ? 88 : 128),
        padding: _selectedSize == 'small'
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg.withValues(alpha: (_opacity[_selectedSize] ?? 100) / 100),
          borderRadius:
              BorderRadius.circular(_selectedSize == 'small' ? 18 : 20),
          border: Border.all(
              color: dark ? const Color(0xFF333333) : const Color(0xFFE8E8E8)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.30 : 0.06),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: _selectedSize == 'small'
            ? _previewSmall(ink, sub, scale, tint)
            : _previewList(ink, sub, scale, tint,
                max: _selectedSize == 'medium' ? 2 : 4),
      ),
    );
  }

  Widget _previewSmall(Color ink, Color sub, double scale, Color tint) {
    final preview = _previewDay;
    final finished =
        !_sample && _todayCourses.isNotEmpty && preview.courses.isEmpty;
    final tomorrow = preview.tomorrow;
    final course = preview.courses.firstOrNull;
    final title = course?.name ?? S.tr(finished ? '今日课程已结束' : '今日无课');
    var line2 = S.tr('明天再来看看');
    if (course != null) {
      final until = _sample ? 15 : _minute(course) - _now;
      line2 = tomorrow
          ? "${S.tr('明天')} · ${_time(course)}"
          : _smallMode == 'time'
              ? _time(course)
              : until > 0
                  ? S.trArgs('还有 {n} 分钟上课', {'n': until})
                  : S.trArgs(
                      '还有 {n} 分钟下课', {'n': _minute(course, end: true) - _now});
    }
    final line3 = course?.classroom ?? '';
    return Row(
      children: [
        Icon(Icons.calendar_month_rounded, size: 16, color: tint),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12 * scale,
                      fontWeight: FontWeight.w700,
                      color: ink)),
              const SizedBox(height: 2),
              Text(line2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.5 * scale, color: sub)),
              if (line3.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(line3,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 9.5 * scale, color: sub)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _previewList(Color ink, Color sub, double scale, Color tint,
      {required int max}) {
    final preview = _previewDay;
    final list = preview.courses;
    final medium = _selectedSize == 'medium';
    final teacher = medium ? _showTeacherMedium : _showTeacherLarge;
    final room = medium ? _showClassroomMedium : _showClassroomLarge;
    final time = medium ? _showTimeMedium : _showTimeLarge;

    final weekday = (_sample ? 1 : DateTime.now().weekday) % 7;
    const days = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    final day = days[(weekday + (preview.tomorrow ? 1 : 0)) % 7];
    final label = S.tr(preview.tomorrow ? '明日' : '今日');

    Widget row(Course course) {
      final detail = [
        if (time) _time(course),
        if (teacher && course.teacher.isNotEmpty) course.teacher,
      ].join(' · ');
      return Row(children: [
        Icon(Icons.article_outlined, color: tint, size: 16),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(course.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12 * scale,
                      fontWeight: FontWeight.w700,
                      color: ink)),
              for (final line in [detail, if (room) course.classroom])
                if (line.isNotEmpty)
                  Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.5 * scale, color: sub)),
            ],
          ),
        ),
      ]);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Text(list.isEmpty ? S.tr('今日课表') : '$label · ${S.tr(day)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5 * scale,
                    fontWeight: FontWeight.w700,
                    color: ink)),
          ),
          if (list.length > max)
            Text(S.trArgs('还有 {n} 门', {'n': list.length - max}),
                style: TextStyle(fontSize: 9.5 * scale, color: sub)),
        ]),
        if (list.isEmpty)
          SizedBox(
              height: 112,
              child: Center(
                  child: Text(S.tr(_todayCourses.isEmpty ? '今天没有课' : '今日课程已结束'),
                      style: TextStyle(fontSize: 11 * scale, color: sub)))),
        for (var index = 0;
            index < list.length && index < max;
            index += medium ? 1 : 2) ...[
          if (index > 0)
            Divider(height: 1, thickness: 1, color: ink.withValues(alpha: .09)),
          ConstrainedBox(
            constraints:
                BoxConstraints(minHeight: list.length <= max ~/ 2 ? 116 : 60),
            child: Row(children: [
              Expanded(child: row(list[index])),
              if (!medium && list.length > 1) ...[
                const SizedBox(width: 10),
                Expanded(
                    child: index + 1 < list.length
                        ? row(list[index + 1])
                        : const SizedBox.shrink()),
              ],
            ]),
          ),
        ],
      ],
    );
  }

  Future<void> _refreshNow() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await _pending;
      await WidgetSyncService.syncTodayCourses();
      final snapshot = await WidgetSyncStatus.read();
      final counts = await WidgetSyncService.renderNow();
      final count = counts.entries
          .where((entry) => entry.key.startsWith('schedule'))
          .fold<int>(0, (total, entry) => total + entry.value);
      await _load();
      if (!mounted) return;
      final message = snapshot.ok != true
          ? S.tr('课表同步未完成，请重试')
          : counts.isEmpty
              ? S.tr('已请求刷新，请在桌面查看')
              : count == 0
                  ? S.tr('尚未添加此组件')
                  : S.trArgs('已刷新 {n} 个课表组件', {'n': count});
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Widget _card({required List<Widget> children}) => AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        radius: AppTheme.radiusLg,
        bordered: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  Widget _rowTitle(BuildContext context, String text) => Text(text,
      style: TextStyle(
          fontSize: AppTheme.fontBody,
          fontWeight: FontWeight.w600,
          color: context.textPrimary));

  Widget _tablePicker(BuildContext context) {
    return DropdownButtonFormField<String>(
      value: _tableId,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: BorderSide(color: context.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: BorderSide(color: context.borderColor),
        ),
      ),
      style: TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary),
      items: [
        DropdownMenuItem(
            value: '',
            child:
                Text('跟随当前课表${_activeName.isEmpty ? '' : '（$_activeName）'}')),
        for (final t in _tables)
          DropdownMenuItem(value: t.id, child: Text(t.name)),
      ],
      onChanged: (v) => _apply(
          () => _tableId = v ?? '', () => WidgetPrefs.setTableId(v ?? '')),
      dropdownColor: context.cardColor,
    );
  }

  Widget _segmented(
    BuildContext context, {
    required List<(String, String)> options,
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    final active = context.actionColor;
    return Row(
      children: [
        for (final o in options) ...[
          Expanded(
            child: InkWell(
              onTap: () => onChanged(o.$1),
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value == o.$1 ? context.subtleFill : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(
                    color: value == o.$1 ? active : context.borderColor,
                    width: 1,
                  ),
                ),
                child: Text(
                  S.tr(o.$2),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    fontWeight:
                        value == o.$1 ? FontWeight.w600 : FontWeight.w400,
                    color: context.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          if (o != options.last) const SizedBox(width: 8),
        ],
      ],
    );
  }

  Widget _switchRow(BuildContext context, String title, bool value,
          ValueChanged<bool> onChanged,
          {String? subtitle}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.tr(title),
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          color: context.textPrimary)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(S.tr(subtitle),
                        style: TextStyle(
                            fontSize: AppTheme.fontCaption,
                            color: context.textTertiary)),
                  ],
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      );
}
