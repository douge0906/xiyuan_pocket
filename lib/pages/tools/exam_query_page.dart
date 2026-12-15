import 'dart:convert';
import 'package:share_plus/share_plus.dart';
import '../../services/exam_plan.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/state_views.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/academic_term.dart';
import '../../models/course_model.dart';
import '../../services/storage_service.dart';
import '../../widgets/course_grid_widgets.dart';
import 'campus_map_page.dart';
import '../../services/api_service.dart';
import '../../services/app_locale.dart';
import '../../services/exam_storage.dart';
import '../../services/widget_sync_service.dart';
import '../../providers/user_config_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/loading_overlay.dart';
import '../../widgets/semester_picker.dart';
import '../../widgets/site_links.dart';
import '../../widgets/app_card.dart';
import '../../widgets/course_date_picker.dart';
import '../../widgets/course_time_picker.dart';
import '../../widgets/coach_tip.dart';
import '../../widgets/entry_dialog.dart';

/// 考试安排（v2.4.5 起与「成绩查询」彻底分开，各自独立页面）。
///
/// - 不再要求输入账密：直接使用「用户页已绑定的统一认证账号」。
/// - v2.4.7：**可选学期**（最近 6 个学期，默认当前学期）。
/// - 「本学期还没有考试安排」属于正常状态（开学初很常见），按空状态展示，
///   不计为失败 —— 教务系统此时返回 200 + 空列表。
class ExamQueryPage extends ConsumerStatefulWidget {
  const ExamQueryPage({super.key,this.courseName});
  final String? courseName;

  @override
  ConsumerState<ExamQueryPage> createState() =>
      _ExamQueryPageState();
}

class _ExamQueryPageState extends ConsumerState<ExamQueryPage> {
  Set<ExamRow> _changed = {};
  Timer? _clock;
  bool _sharing = false;

  Future<void> _export() async {
    if (_sharing) return;
    final now = DateTime.now();
    final plan = ExamPlan(_exams, now);
    if (plan.timed.isEmpty) {
      _toast(S.tr('没有起止时间完整的待考安排'));
      return;
    }
    setState(() => _sharing = true);
    try {
      final content = plan.calendar(now);
      const name = '掌上锡院-考试安排.ics';
      await Share.shareXFiles([XFile.fromData(utf8.encode(content), mimeType: 'text/calendar', name: name)], fileNameOverrides: [name]);
    } catch (_) {
      if (mounted) _toast(S.tr('日历导出失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  bool _checking = true;
  bool _credentialBound = false;

  bool _querying = false;
  int _seconds = 0;
  Timer? _timer;

  List<Map<String, dynamic>> _exams = [];

  List<ExamRow> _displayOrder(ExamPlan plan) {
    int section(ExamRow row, DateTime? day) =>
        day == null ? 1 : (plan.finished.contains(row) ? 2 : 0);

    final entries = [
      for (final (index, row) in _exams.indexed)
        (
          index: index,
          row: row,
          day: ExamStorage.parseDate(row['date']?.toString()),
          minute: WeekExam._minutes(row['start_time']?.toString() ?? '') ?? 1440,
        ),
    ];
    entries.sort((a, b) {
      final group = section(a.row, a.day);
      final bySection = group.compareTo(section(b.row, b.day));
      if (bySection != 0) return bySection;
      if (a.day != null && b.day != null) {
        final byDay = a.day!.compareTo(b.day!);
        if (byDay != 0) return group == 2 ? -byDay : byDay;
        final byTime = a.minute.compareTo(b.minute);
        if (byTime != 0) return byTime;
      }
      return a.index.compareTo(b.index);
    });
    return [for (final entry in entries) entry.row];
  }
  String? _semester;
  bool _fromCache = false;
  DateTime? _cacheUpdatedAt;
  String? _errorText;

  /// 已选学期（学年码 / 学期码，3=第1学期、12=第2学期）
  String _xnm = '';
  String _xqm = '';

  @override
  void initState() {
    super.initState();
    if(widget.courseName!=null){WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openAddDialog();});}
    final current = _semesterOptions().first;
    _xnm = current.xnm;
    _xqm = current.xqm;
    _bootstrap();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _exams.isNotEmpty) setState(() {});
    });
  }

  /// 首次进入：先读本地缓存；**没有缓存时自动查一次** ——
  /// 查询按钮已收到右上角（刷新），不留「进去一片空白、不知道要点哪」的死路。
  Future<void> _bootstrap() async {
    await _load();
    await _loadCache();
    if (mounted && _credentialBound && _exams.isEmpty && !_querying) {
      unawaited(_query());
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  /// 可选学期：当前学期往前共 8 个（4 学年）。
  ///
  /// 学期码唯一真源见 `models/academic_term.dart` —— 原来这里 `month >= 8` 的
  /// 写法在 1 月会把寒假算成「第二学期」，查出来是空的。
  static List<({String xnm, String xqm, String label})> _semesterOptions() {
    return [
      for (final t in recentAcademicTerms(8))
        (
          xnm: t.xnm,
          xqm: t.xqm,
          label: shortTermLabel(t),
        ),
    ];
  }

  String get _selectedLabel {
    for (final o in _semesterOptions()) {
      if (o.xnm == _xnm && o.xqm == _xqm) return o.label;
    }
    return S.trArgs('{y} 学年', {'y': _xnm});
  }

  Future<void> _pickSemester() async {
    final options = _semesterOptions();
    var currentIndex = 0;
    for (var i = 0; i < options.length; i++) {
      if (options[i].xnm == _xnm && options[i].xqm == _xqm) currentIndex = i;
    }
    final picked = await showSemesterPicker(
      context,
      labels: options.map((o) => o.label).toList(),
      currentIndex: currentIndex,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _xnm = options[picked].xnm;
      _xqm = options[picked].xqm;
      // 换了学期，之前的结果不属于它，清掉等重新查询
      _changed = {};
      _exams = [];
      _semester = null;
      _fromCache = false;
      _cacheUpdatedAt = null;
      _errorText = null;
    });
  }

  Future<void> _load() async {
    // 配置来自 userConfigProvider（唯一数据源）
    final config = await ref.read(userConfigProvider.notifier).ensureLoaded();
    if (!mounted) return;
    setState(() {
      _checking = false;
      // 本地版「绑定」的语义 = 本地已填写统一认证账号
      _credentialBound = config.username.trim().isNotEmpty;
    });
  }

  Future<void> _loadCache() async {
    final cached = await ExamStorage.loadExams();
    if (cached.isEmpty || !mounted) return;
    final semester = await ExamStorage.loadSemester();
    final updatedAt = await ExamStorage.loadUpdatedAt();
    if (!mounted) return;
    setState(() {
      _exams = cached;
      _semester = semester;
      _fromCache = true;
      _cacheUpdatedAt = updatedAt;
    });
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

  Future<void> _query() async {
    // 🔴 重入保护：连点刷新会并发查询，后完成的旧请求覆盖新学期的数据
    //    （考试缓存是单槽）→ 首页的「最近考试倒计时」也会跟着错。
    if (_querying) return;
    setState(() {
      _querying = true;
      _errorText = null;
    });
    _startTimer();

    final term = currentAcademicTerm();
    final current = _xnm == term.xnm && _xqm == term.xqm;
    var fallbackApplied = false;
    try {
      // 不传账密：用本机已保存的凭证；学期用当前选择的
      final owner = await StorageService.accountOwner();
      if (owner == null) return;
      final resp = await ApiService.fetchExams(
        xnm: _xnm,
        xqm: _xqm,
      );
      if (owner != await StorageService.accountOwner() || !mounted) return;
      final data = resp['data'] as Map<String, dynamic>? ?? {};
      final rawList = (data['exams'] as List<dynamic>?) ?? [];
      final parsed =
          rawList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (current && parsed.isNotEmpty) {
        await ExamStorage.saveExams(parsed, expectedOwner: owner, semester: data['semester'] as String?);
      }
      unawaited(WidgetSyncService.syncExamWidget());
      // 合并后重新读取：保留本地手动项，避免界面只显示本次教务结果。
      final merged = current ? await ExamStorage.loadExams() : parsed;
      final retained = parsed.isEmpty &&
          merged.any((row) => row['source'] == ExamStorage.sourceServer);
      final last = retained ? await ExamStorage.loadUpdatedAt() : null;
      if (!mounted) return;
      setState(() {
        _changed = retained || _semester != data['semester']
            ? <ExamRow>{} : ExamPlan.changes(_exams, merged);
        _exams = merged;
        _semester = data['semester'] as String?;
        _fromCache = retained;
        _cacheUpdatedAt = last;
      });
      if (retained) {
        _toast(S.tr('本次未查到考试，保留上次安排'));
      } else if (parsed.isEmpty) {
        _toast(S.tr('本学期暂无考试安排'));
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      // 查询失败但本地有缓存 → 继续展示缓存（不把已有内容清空）
      final cached = await ExamStorage.loadExams();
      if (current && cached.isNotEmpty && mounted) {
        final semester = await ExamStorage.loadSemester();
        final updatedAt = await ExamStorage.loadUpdatedAt();
        fallbackApplied = true;
        if (!mounted) return;
        setState(() {
          _exams = cached;
          _semester = semester;
          _fromCache = true;
          _cacheUpdatedAt = updatedAt;
        });
      } else if (mounted) {
        final text = msg.isEmpty ? S.tr('查询失败，请稍后重试') : msg;
        setState(() => _errorText = text);
        // 失败必须**明确弹横条**：此前只把错误写进页面主体，
        // 用户容易当成「点了没反应 / 获取失败也没反馈」。
        _toast(text);
      }
    } finally {
      _stopTimer();
      if (mounted) setState(() => _querying = false);
    }
    if (fallbackApplied) {
      _toast(S.tr('教务系统暂时无法访问，已显示上次缓存的考试安排'));
    }
  }

  Widget _textField(TextEditingController ctl, String hint, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctl,
        decoration: EntryDialog.field(context, hint, icon: icon),
      ),
    );
  }

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// 日期字段：只读，点击弹 App 内日期选择器，不再手填文本。
  Widget _dateField(TextEditingController ctl, String hint, BuildContext ctx) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctl,
        readOnly: true,
        onTap: () async {
          final now = DateTime.tryParse(ctl.text.trim()) ?? DateTime.now();
          // App 内自制选择器（同 course_date_picker.dart 的主题化对话框），
          // 系统那个的圆角/配色/字号都不跟主题走，和旁边的输入框格格不入。
          final d = await showCourseDatePicker(
            context: ctx,
            initialDate: now,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            helpText: S.tr('选择考试日期'),
          );
          if (d != null) ctl.text = _fmtDate(d);
        },
        decoration: EntryDialog.field(ctx, hint, icon: Icons.calendar_today_outlined),
      ),
    );
  }

  /// 时间字段：只读，点击弹 App 内时间选择器，不再手填文本。
  Widget _timeField(TextEditingController ctl, String hint, BuildContext ctx) {
    TimeOfDay? initial;
    final parts = ctl.text.trim().split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null) initial = TimeOfDay(hour: h, minute: m);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctl,
        readOnly: true,
        onTap: () async {
          // 同样是自制滚轮（course_time_picker.dart）：系统 showTimePicker
          // 是 Material 3 表盘，配色与圆角跟 App 完全不搭。
          final t = await showCourseTimePicker(
            context: ctx,
            initialTime: initial ?? TimeOfDay.now(),
            helpText: hint,
          );
          if (t != null) ctl.text = _fmtTime(t);
        },
        decoration: EntryDialog.field(ctx, hint, icon: Icons.schedule_rounded),
      ),
    );
  }

  /// 手动添加一场考试（标记为 manual，教务同步不会覆盖）。
  Future<void> _openAddDialog() async {
    final nameCtl = TextEditingController(text:widget.courseName);
    final dateCtl = TextEditingController();
    final timeCtl = TextEditingController();
    final endTimeCtl = TextEditingController();
    final roomCtl = TextEditingController();
    final teacherCtl = TextEditingController();
    String? error;

    final route = DialogRoute<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => EntryDialog(
          title: S.tr('手动添加考试'),
          action: S.tr('添加'),
          error: error,
          children: [
            _textField(nameCtl, S.tr('科目名称'), Icons.menu_book_outlined),
            const SizedBox(height: 6),
            Text(S.tr('考试时间'),
                style: TextStyle(
                    color: ctx.textSecondary,
                    fontSize: AppTheme.fontSmall,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            _dateField(dateCtl, S.tr('选择考试日期'), ctx),
            LayoutBuilder(builder: (context, bounds) {
              final start = _timeField(timeCtl, S.tr('开始时间'), ctx);
              final end = _timeField(endTimeCtl, S.tr('结束时间'), ctx);
              if (bounds.maxWidth < 286 ||
                  MediaQuery.textScalerOf(ctx).scale(14) > 17) {
                return Column(children: [start, end]);
              }
              return Row(children: [
                Expanded(child: start),
                const SizedBox(width: 8),
                Expanded(child: end)
              ]);
            }),
            const SizedBox(height: 6),
            Text(S.tr('考试信息（可选）'),
                style: TextStyle(
                    color: ctx.textSecondary,
                    fontSize: AppTheme.fontSmall,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            _textField(roomCtl, S.tr('地点'), Icons.place_outlined),
            _textField(teacherCtl, S.tr('教师'), Icons.person_outline),
          ],
          onSave: () {
            final name = nameCtl.text.trim();
            final date = dateCtl.text.trim();
            if (name.isEmpty) {
              setDialog(() => error = S.tr('请填写科目名称'));
              return;
            }
            if (DateTime.tryParse(date) == null) {
              setDialog(() => error = S.tr('请选择考试日期'));
              return;
            }
            if (timeCtl.text.isNotEmpty &&
                endTimeCtl.text.isNotEmpty &&
                timeCtl.text.compareTo(endTimeCtl.text) >= 0) {
              setDialog(() => error = S.tr('结束时间应晚于开始时间'));
              return;
            }
            Navigator.of(ctx).pop(true);
          },
        ),
      ),
    );
    final confirmed =
        await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;

    if (confirmed != true) {
      for (final c in [
        nameCtl,
        dateCtl,
        timeCtl,
        endTimeCtl,
        roomCtl,
        teacherCtl
      ]) {
        c.dispose();
      }
      return;
    }

    final payload = <String, String>{
      'name': nameCtl.text.trim(),
      'date': dateCtl.text.trim(),
      'start_time': timeCtl.text.trim(),
      'end_time': endTimeCtl.text.trim(),
      'classroom': roomCtl.text.trim(),
      'teacher': teacherCtl.text.trim(),
    };
    for (final c in [
      nameCtl,
      dateCtl,
      timeCtl,
      endTimeCtl,
      roomCtl,
      teacherCtl
    ]) {
      c.dispose();
    }
    if (!mounted) return;

    final list = await ExamStorage.addManualExam(payload);
    if (!mounted) return;
    setState(() => _exams = list);
    unawaited(WidgetSyncService.syncExamWidget());
    _toast(S.tr('已添加手动考试'));
  }

  /// 删除一场考试（仅手动项在界面上提供入口）。
  ///
  /// 删除可撤销，所以不再先弹确认框：直接删掉，在 SnackBar 里给「撤销」。
  /// 误点一次的成本从「两个弹窗」降到「一次撤销」。
  Future<void> _deleteExam(Map<String, dynamic> exam) async {
    final id = (exam['id'] ?? '').toString();
    if (id.isEmpty) return;
    final name = (exam['name'] ?? S.tr('未命名考试')).toString();
    final index = _exams.indexWhere((e) => (e['id'] ?? '').toString() == id);
    final list = await ExamStorage.removeExam(id);
    if (!mounted) return;
    setState(() => _exams = list);
    unawaited(WidgetSyncService.syncExamWidget());
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(S.trArgs('已删除「{name}」', {'name': name})),
        action: SnackBarAction(
          label: S.tr('撤销'),
          onPressed: () async {
            final restored = await ExamStorage.restoreExam(exam, index: index);
            if (!mounted) return;
            setState(() => _exams = restored);
            unawaited(WidgetSyncService.syncExamWidget());
          },
        ),
      ));
  }

  Future<void> _openExternal(String url) async {
    try {
      // 跳系统浏览器：内嵌 WebView 打开官网会错位、遮挡，体验差。
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _toast(S.trArgs('打开失败：{e}', {'e': '$e'}));
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('考试安排'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: context.styledBarColor,
        foregroundColor: context.actionColor,
        elevation: 0, // 2026-10-13：原 0.5 会在顶部多一道浅阴影，与全局 appBarTheme（0）不一致
        // 仿掌上徐工：右上角一个刷新按钮（取代原来的大查询按钮）
        actions: [
          IconButton(
            onPressed: _querying ? null : _openAddDialog,
            tooltip: S.tr('手动添加考试'),
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            onPressed: _querying ? null : _query,
            tooltip: S.tr('刷新考试安排'),
            icon: _querying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _checking
          ? const LoadingState()
          : Stack(
              children: [
                // 🔴 2026-12-11 白屏修复：ListView 必须是「非定位子项」。
                //    下面的 FirstUseTip 在树里恒为 0×0（它真正的界面走 Overlay），
                //    如果列表也塞进 Positioned.fill，Stack 里就只剩定位子项 +
                //    一个 0 尺寸子项，宽松约束下 Stack 会把自己收成 0×0，
                //    整页就是一片白（查询时反而正常，因为那时 tip 被移除）。
                ListView(
                  padding: const EdgeInsets.fromLTRB(
                      20, 16, 20, 32), // v1.7.1 统一页面边距：原 16
                  children: [
                    _buildSemesterRow(),
                    const SizedBox(height: 16),
                    ..._buildBody(),
                    const SizedBox(height: 20),
                    _buildJwglEntry(),
                    const SizedBox(height: 8),
                    SiteLinksRow(onOpen: _openExternal),
                  ],
                ),
                if (_querying)
                  Positioned.fill(child: LoadingOverlay(seconds: _seconds)),
                if (!_querying)
                  const FirstUseTip(
                    id: 'exam_manual',
                    title: '补充考试安排',
                    message: '点右上角的加号可添加考试。手动添加的考试会保留，不会被教务同步覆盖。',
                    inset: 58,
                  ),
              ],
            ),
    );
  }

  /// 学期选择（点击弹出选择面板）
  Widget _buildSemesterRow() {
    return AppCard(
      radius: AppTheme.radiusMd,
      bordered: true,
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: _querying ? null : _pickSemester,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.date_range_rounded,
                    size: 20, color: context.textTertiary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _selectedLabel,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary,
                    ),
                  ),
                ),
                Icon(Icons.keyboard_arrow_down_rounded,
                    size: 22, color: context.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBody() {
    if (_errorText != null && _exams.isEmpty) {
      return [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: context.dangerColor.withValues(alpha: 0.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_rounded,
                  size: 20, color: context.dangerColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    height: 1.5,
                    color: context.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ];
    }

    if (_exams.isEmpty) {
      return [
        _emptyState(Icons.event_busy_outlined,
            _semester == null
                ? S.tr('还没有查询结果，点右上角刷新开始查询')
                : S.tr('该学期暂无考试安排')),
      ];
    }

    final plan = ExamPlan(_exams, DateTime.now());
    final remaining = _exams.length - plan.finished.length;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            S.trArgs('还剩 {n} 门考试', {'n': remaining}),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: context.textTertiary),
          ),
        ),
      ),
      if (_semester != null)
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Row(
            children: [
              // 大字体 + 窄屏时学期名会顶出去，留成可收缩的一格。
              Flexible(
                child: Text(
                  _semester!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontBody,
                    fontWeight: FontWeight.w600,
                    color: context.textSecondary,
                  ),
                ),
              ),
              if (_fromCache) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: context.warningColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Text(
                    _cacheUpdatedAt == null
                        ? S.tr('缓存')
                        : S.trArgs('缓存 {m}/{d}', {
                            'm': _cacheUpdatedAt!.month,
                            'd': _cacheUpdatedAt!.day,
                          }),
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary),
                  ),
                ),
              ],
            ],
          ),
        ),
      if (plan.timed.isNotEmpty) ...[
        OutlinedButton.icon(
          onPressed: _sharing ? null : _export,
          icon: const Icon(Icons.event_available_outlined, size: 19),
          label: Text(S.trArgs('导出 {n} 场考试到日历', {'n': plan.timed.length})),
        ),
      ],
      for (final e in _displayOrder(plan))
        _ExamTile(exam: e, onDelete: () => _deleteExam(e),
          conflict: plan.conflicts.contains(e), changed: _changed.contains(e),
          done: plan.finished.contains(e)),
      if (plan.timed.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 14),
          child: Text(S.tr('仅导出起止时间完整的未结束考试。导入系统日历后，可提前 1 天和 2 小时提醒。安排变更后请核对日历。'),
            style: TextStyle(fontSize: AppTheme.fontSmall, height: 1.45, color: context.textSecondary)),
        ),
    ];
  }

  Widget _buildJwglEntry() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        onPressed: () => _openExternal(kJwglLoginUrl),
        icon: const Icon(Icons.open_in_new_rounded, size: 19),
        label: Text(S.tr('在教务系统查询'),
            style: const TextStyle(
                fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: context.textSecondary,
          side: BorderSide(color: context.borderColor),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
        ),
      ),
    );
  }

  Widget _emptyState(IconData icon, String text) {
    return EmptyState(
      icon: icon,
      artVariant: EmptyArtVariant.calendar,
      message: text,
    );
  }

}

/// 单场考试卡片（版式仿掌上徐工）：
/// 课程名与地点在首行。手动标记复用教师行，删除按钮独立于正文布局。
class _ExamTile extends StatelessWidget {
  final Map<String, dynamic> exam;
  final VoidCallback? onDelete;

  final bool conflict;
  final bool changed;
  final bool done;
  const _ExamTile({required this.exam, this.onDelete, required this.conflict,
    required this.changed, required this.done});

  @override
  Widget build(BuildContext context) {
    final muted = context.textSecondary;
    final name = (exam['name'] ?? S.tr('未知科目')).toString();
    final startT = (exam['start_time'] ?? '').toString();
    final endT = (exam['end_time'] ?? '').toString();
    final date = ExamStorage.parseDate(exam['date']?.toString());
    final endDate = ExamStorage.parseDate(exam['end_date']?.toString());
    final crossesDay = date != null && endDate != null && endDate.isAfter(date);
    final endLabel =
        crossesDay ? '${endDate.month}/${endDate.day} $endT' : endT;
    final rangeT = endT.isNotEmpty ? '$startT-$endLabel' : startT;
    final time = (exam['raw_time'] ?? '').toString().isNotEmpty
        ? exam['raw_time'].toString()
        : '${exam['date'] ?? ''} $rangeT'.trim();
    final classroom = (exam['classroom'] ?? '').toString();
    final teacher = (exam['teacher'] ?? '').toString();
    // 教务系统不给「补考」标志位，用课程名判断（补考科目名里带「补考」）。
    final isResit = name.contains('补考');
    final isManual = exam['source'] == ExamStorage.sourceManual;
    final now = DateTime.now();
    final days = _daysUntil(exam, now);
    final active = !done && ExamStorage.upcoming([exam], now).any((entry) => entry.rank(now) == 0);

    Widget badge(String label, Color tone) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(tone, context.textPrimary, .55))),
        );

    final canDelete = isManual && onDelete != null;
    final content = AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      radius: AppTheme.radiusMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontTitle,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
              ),
              if (classroom.isNotEmpty) ...[
                const SizedBox(width: 8),
                Icon(Icons.place_outlined, size: 15, color: muted),
                const SizedBox(width: 2),
                // 教室名可能很长（「笃学楼 A 座 305」），必须可收缩，
                // 否则会把这一行顶爆（窄屏 + 大字体时最明显）。
                Flexible(
                  child: Text(classroom,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall, color: muted)),
                ),
              ],
              if (canDelete) const SizedBox(width: 32),
            ],
          ),
          if (isResit || done || conflict || changed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (conflict) badge(S.tr('考试时间冲突'), context.dangerColor),
                  if (changed) badge(S.tr('新增或有调整'), context.warningColor),
                  if (isResit) badge(S.tr('补考'), context.dangerColor),
                  if (done) badge(S.tr('已完成'), context.successColor),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 15, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(time,
                    style:
                        TextStyle(fontSize: AppTheme.fontBody, color: muted)),
              ),
              if (!done && (active || (days != null && days >= 0)))
                Text(active ? S.tr('进行中') : S.trArgs('{n} 天', {'n': days}),
                    style:
                        TextStyle(fontSize: AppTheme.fontBody, color: muted)),
            ],
          ),
          // 教师行预留最小高度槽位：有无教师都占同一行，避免卡片高低不齐。
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 20),
            child: Row(
              children: [
                if (teacher.isNotEmpty) ...[
                  Icon(Icons.person_outline_rounded, size: 15, color: muted),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(teacher,
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall, color: muted)),
                ),
                if (isManual)
                  Text(S.tr('手动'),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall, color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
    // 保留完整点击区域，不让 IconButton 的最小尺寸撑高标题行。
    final card = !canDelete
        ? content
        : Stack(children: [
            content,
            Positioned(
              top: 0,
              right: 4,
              child: IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                tooltip: S.tr('删除此考试'),
                color: muted,
              ),
            ),
          ]);
    if (!done) return card;
    // 斜线单独盖在卡片上（`AppCard` 自带外边距，所以不套 Positioned.fill
    // 到外层，而是按卡片自身尺寸画，线不会跑到两张卡之间）。
    return Stack(
      children: [
        // 不用 Opacity 把玻璃卡片隔进离屏图层，保留底层取样和状态标记的对比度。
        if (context.designStyle.isClassic)
          Opacity(opacity: 0.66, child: card)
        else
          card,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _DoneStrikePainter(
                bottomGap: 12,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white.withValues(alpha: 0.30)
                    : const Color(0xFF9CA3AF).withValues(alpha: 0.70),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 距考试还有几天（`date` 形如 `2026-07-08`）。
  int? _daysUntil(Map<String, dynamic> e, DateTime today) {
    final d = ExamStorage.parseDate(e['date']?.toString());
    if (d == null) return null;
    return DateTime.utc(d.year, d.month, d.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }
}

/// 已完成考试的斜线：左上角划到右下角，两端各留 6px 不压边框。
class _DoneStrikePainter extends CustomPainter {
  _DoneStrikePainter({required this.color, this.bottomGap = 0});

  final Color color;

  /// 卡片自带的底部外边距：斜线不能画进这个缝里，否则会看到一条
  /// 悬在两张卡之间的灰线，像穿帮。
  final double bottomGap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(6, 6),
      Offset(size.width - 6, size.height - bottomGap - 6),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DoneStrikePainter old) =>
      old.color != color || old.bottomGap != bottomGap;
}

class ExamSync {
  static Future<void>? _running;
  static DateTime? _attempt;

  static Future<void> refresh({bool force = false}) =>
      _running ??= _update(force).whenComplete(() => _running = null);

  static Future<void> _update(bool force) async {
    try {
      final now = DateTime.now();
      if (!force &&
          _attempt != null &&
          now.difference(_attempt!) < const Duration(minutes: 10)) {
        return;
      }
      final owner = await StorageService.accountOwner();
      if (owner == null) return;
      final account = (await StorageService.loadUserConfig()).username;
      if (account.trim().isEmpty) return;
      final last = await ExamStorage.loadUpdatedAt();
      if (!force &&
          last != null &&
          now.difference(last).inHours < 6 &&
          last.day == now.day) {
        return;
      }
      _attempt = now;
      final term = currentAcademicTerm();
      final response =
          await ApiService.fetchExams(xnm: term.xnm, xqm: term.xqm);
      final data = response['data'] as Map;
      final rows = (data['exams'] as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (rows.isEmpty ||
          (await StorageService.loadUserConfig()).username != account) {
        return;
      }
      await ExamStorage.saveExams(rows, expectedOwner: owner, semester: data['semester'] as String?);
      await WidgetSyncService.syncExamWidget();
    } catch (_) {
      return;
    }
  }
}

class WeekExam {
  const WeekExam(this.day, this.entry);

  final DateTime day;
  final Map<String, dynamic> entry;

  String get id => "exam:${entry['id']}";
  String get title => _text('name').isEmpty ? S.tr('未命名考试') : _text('name');
  String get room => _text('classroom');
  String get start => _text('start_time');
  String get end => _text('end_time');
  DateTime? get _endDay => ExamStorage.parseDate(_text('end_date'));
  String get time {
    if (start.isEmpty) return S.tr('时间待定');
    if (end.isEmpty) return start;
    final until = _endDay;
    if (until != null && until.isAfter(day)) {
      return '$start–${until.month}/${until.day} $end';
    }
    return '$start–$end';
  }

  String get date => '${day.month}/${day.day}';
  String _text(String field) => (entry[field] ?? '').toString().trim();

  static int? _minutes(String value) {
    final match = RegExp(r'^(\d{1,2})[:：](\d{2})').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    return hour < 24 && minute < 60 ? hour * 60 + minute : null;
  }

  static List<WeekExam> forWeek(
      List<Map<String, dynamic>> data, DateTime start, int week) {
    final monday = DateTime(start.year, start.month,
        start.day - start.weekday + 1 + (week - 1) * 7);
    final until = DateTime(monday.year, monday.month, monday.day + 7);
    final exams = <WeekExam>[];
    for (final entry in data) {
      final day = ExamStorage.parseDate(entry['date']?.toString());
      if (day == null || day.isBefore(monday) || !day.isBefore(until)) continue;
      exams.add(WeekExam(day, entry));
    }
    exams.sort((left, right) {
      final order = left.day.compareTo(right.day);
      if (order != 0) return order;
      return (_minutes(left.start) ?? 1440)
          .compareTo(_minutes(right.start) ?? 1440);
    });
    return exams;
  }

  Course? inGrid(List<CourseBlock> blocks, int week) {
    final from = _minutes(start);
    if (from == null) return null;
    final to =
        _endDay?.isAfter(day) == true ? from + 1 : _minutes(end) ?? from + 1;
    if (to <= from) return null;
    final covered = blocks.where((block) {
      final times = block.time.split('\n');
      if (times.length < 2) return false;
      final first = _minutes(times.first);
      final last = _minutes(times.last);
      return first != null && last != null && from < last && to > first;
    }).toList();
    if (covered.isEmpty) return null;
    return Course(
      id: id,
      name: "${S.tr('考试')} · $title",
      classroom: room,
      teacher: time,
      weekday: day.weekday,
      startSlot: covered.first.start,
      endSlot: covered.last.end,
      weeks: '$week',
      colorValue: AppTheme.warning.toARGB32(),
    );
  }

  static Future<void> show(BuildContext context, List<WeekExam> exams) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        backgroundColor: context.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.radiusLgAll,
          side: BorderSide(color: context.borderColor),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                  child: Text(S.tr('考试安排'),
                      style: TextStyle(
                          color: context.textPrimary,
                          fontSize: AppTheme.fontTitle,
                          fontWeight: FontWeight.w600))),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: S.tr('关闭'),
                  icon: const Icon(Icons.close)),
            ]),
            Flexible(
                child: ListView.separated(
              shrinkWrap: true,
              itemCount: exams.length,
              separatorBuilder: (_, __) => Divider(color: context.borderColor),
              itemBuilder: (context, index) {
                final exam = exams[index];
                final building = CampusMapPage.classroomTarget(exam.room);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(exam.title),
                  trailing: building == null
                      ? null
                      : IconButton(
                          tooltip: S.tr('在地图中查看考场楼栋'),
                          icon: const Icon(Icons.map_outlined),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CampusMapPage(initialBuilding: building),
                            ),
                          ),
                        ),
                  subtitle: Text([
                    '${exam.date}   ${exam.time}',
                    if (exam.room.isNotEmpty) exam.room,
                    if (exam._text('teacher').isNotEmpty) exam._text('teacher'),
                    if (exam.entry['source'] == ExamStorage.sourceChaoxing)
                      S.tr('学习通'),
                  ].join('\n')),
                );
              },
            )),
          ]),
        ),
      ),
    );
  }
}

class WeekExamBar extends StatelessWidget {
  const WeekExamBar({super.key, required this.exams});

  final List<WeekExam> exams;

  @override
  Widget build(BuildContext context) {
    if (exams.isEmpty) return const SizedBox.shrink();
    return Material(
      color: context.cardColor,
      child: InkWell(
        onTap: () => WeekExam.show(context, exams),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            const Icon(Icons.event_note_rounded,
                color: AppTheme.warning, size: 20),
            const SizedBox(width: 8),
            Text("${S.tr('考试')} ${exams.length}",
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            Expanded(
                child: Text(
                    '${exams.first.date}  ${exams.first.time}  ${exams.first.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis)),
            Icon(Icons.chevron_right, color: context.textSecondary),
          ]),
        ),
      ),
    );
  }
}
