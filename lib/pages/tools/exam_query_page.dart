import 'dart:async';

import 'package:flutter/material.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/state_views.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/academic_term.dart';
import '../../services/api_service.dart';
import '../../services/exam_storage.dart';
import '../../services/widget_sync_service.dart';
import '../../providers/user_config_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/loading_overlay.dart';
import '../../widgets/semester_picker.dart';
import '../../widgets/site_links.dart';
import '../../widgets/app_card.dart';
import '../../widgets/course_date_picker.dart';
import '../../widgets/course_time_picker.dart';

/// 考试安排（v2.4.5 起与「成绩查询」彻底分开，各自独立页面）。
///
/// - 不再要求输入账密：直接使用「用户页已绑定的统一认证账号」。
/// - v2.4.7：**可选学期**（最近 6 个学期，默认当前学期）。
/// - 「本学期还没有考试安排」属于正常状态（开学初很常见），按空状态展示，
///   不计为失败 —— 教务系统此时返回 200 + 空列表。
class ExamQueryPage extends ConsumerStatefulWidget {
  const ExamQueryPage({super.key});

  @override
  ConsumerState<ExamQueryPage> createState() =>
      _ExamQueryPageState();
}

class _ExamQueryPageState extends ConsumerState<ExamQueryPage> {
  /// 还没考的考试门数。
  ///
  /// 2026-11-27 第 5 条顺带修的：原来直接用 `_exams.length`，考完的也
  /// 算在「还剩 N 门」里 —— 卡片上都画了斜线还说要考，自相矛盾。
  /// 日期解析不出来的（手动加的空日期）算待考，宁可多提醒一次。
  int get _upcomingExamCount {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _exams.where((e) {
      final d = DateTime.tryParse((e['date'] ?? '').toString().trim());
      if (d == null) return true;
      return !DateTime(d.year, d.month, d.day).isBefore(today);
    }).length;
  }
  bool _checking = true;
  bool _credentialBound = false;

  bool _querying = false;
  int _seconds = 0;
  Timer? _timer;

  List<Map<String, dynamic>> _exams = [];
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
    final current = _semesterOptions().first;
    _xnm = current.xnm;
    _xqm = current.xqm;
    _bootstrap();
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
    return '$_xnm 学年';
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

    var fallbackApplied = false;
    try {
      // 不传账密：用本机已保存的凭证；学期用当前选择的
      final resp = await ApiService.fetchExams(
        xnm: _xnm,
        xqm: _xqm,
      );
      final data = resp['data'] as Map<String, dynamic>? ?? {};
      final rawList = (data['exams'] as List<dynamic>?) ?? [];
      final parsed =
          rawList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      await ExamStorage.saveExams(parsed, semester: data['semester'] as String?);
      unawaited(WidgetSyncService.syncExamWidget());
      // 合并后重新读取：保留本地手动项，避免界面只显示本次教务结果。
      final merged = await ExamStorage.loadExams();
      if (!mounted) return;
      setState(() {
        _exams = merged;
        _semester = data['semester'] as String?;
        _fromCache = false;
        _cacheUpdatedAt = null;
      });
      if (parsed.isEmpty) _toast('本学期暂无考试安排');
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      // 查询失败但本地有缓存 → 继续展示缓存（不把已有内容清空）
      final cached = await ExamStorage.loadExams();
      if (cached.isNotEmpty && mounted) {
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
        final text = msg.isEmpty ? '查询失败，请稍后重试' : msg;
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
      _toast('教务系统暂时无法访问，已显示上次缓存的考试安排');
    }
  }

  Widget _textField(TextEditingController ctl, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctl,
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: AppTheme.radiusMdAll),
        ),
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
            helpText: '选择考试日期',
          );
          if (d != null) ctl.text = _fmtDate(d);
        },
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: AppTheme.radiusMdAll),
        ),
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
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          suffixIcon: const Icon(Icons.access_time_outlined, size: 18),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: AppTheme.radiusMdAll),
        ),
      ),
    );
  }

  /// 手动添加一场考试（标记为 manual，教务同步不会覆盖）。
  Future<void> _openAddDialog() async {
    final nameCtl = TextEditingController();
    final dateCtl = TextEditingController();
    final timeCtl = TextEditingController();
    final endTimeCtl = TextEditingController();
    final roomCtl = TextEditingController();
    final teacherCtl = TextEditingController();
    String? error;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: BorderSide(color: context.borderColor),
          ),
          title: Row(
            children: [
              const Expanded(child: Text('手动添加考试')),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(ctx).pop(false),
                icon: Icon(Icons.close_rounded,
                    size: 20, color: context.textTertiary),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            // 🔴 2026-11-22 审查 P1：6 个输入框 + 错误提示原来是不可滚动的
            //    Column，小屏（或键盘弹起时）底部字段会被直接裁掉，
            //    用户根本填不完。这里包一层滚动，键盘弹起也够用。
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _textField(nameCtl, '科目名称'),
                  _dateField(dateCtl, '选择考试日期', ctx),
                  _timeField(timeCtl, '开始时间', ctx),
                  _timeField(endTimeCtl, '结束时间（可选）', ctx),
                  _textField(roomCtl, '地点'),
                  _textField(teacherCtl, '教师'),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(error!,
                          style: const TextStyle(
                              color: Color(0xFFEF4444),
                              fontSize: AppTheme.fontSmall)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消')),
            TextButton(
              onPressed: () {
                final name = nameCtl.text.trim();
                final date = dateCtl.text.trim();
                if (name.isEmpty) {
                  setDialog(() => error = '请填写科目名称');
                  return;
                }
                if (DateTime.tryParse(date) == null) {
                  setDialog(() => error = '日期格式应为 2026-06-15');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) {
      for (final c in [nameCtl, dateCtl, timeCtl, endTimeCtl, roomCtl, teacherCtl]) {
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
    for (final c in [nameCtl, dateCtl, timeCtl, endTimeCtl, roomCtl, teacherCtl]) {
      c.dispose();
    }
    if (!mounted) return;

    final list = await ExamStorage.addManualExam(payload);
    if (!mounted) return;
    setState(() => _exams = list);
    unawaited(WidgetSyncService.syncExamWidget());
    _toast('已添加手动考试');
  }

  /// 删除一场考试（仅手动项在界面上提供入口；删除前二次确认）。
  Future<void> _deleteExam(Map<String, dynamic> exam) async {
    final id = (exam['id'] ?? '').toString();
    if (id.isEmpty) return;
    final name = (exam['name'] ?? '未命名考试').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: context.borderColor),
        ),
        title: Row(
          children: [
            const Expanded(child: Text('删除考试')),
            IconButton(
              tooltip: '关闭',
              onPressed: () => Navigator.of(ctx).pop(false),
              icon: Icon(Icons.close_rounded,
                  size: 20, color: context.textTertiary),
            ),
          ],
        ),
        content: Text('确定要删除「$name」吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final list = await ExamStorage.removeExam(id);
    if (!mounted) return;
    setState(() => _exams = list);
    unawaited(WidgetSyncService.syncExamWidget());
    _toast('已删除');
  }

  Future<void> _openExternal(String url) async {
    try {
      // 跳系统浏览器：内嵌 WebView 打开官网会错位、遮挡，体验差。
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _toast('打开失败：$e');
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: const Text('考试安排',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: context.cardColor,
        foregroundColor: isDark ? Colors.white : AppTheme.primaryColor,
        elevation: 0, // 2026-10-13：原 0.5 会在顶部多一道浅阴影，与全局 appBarTheme（0）不一致
        // 仿掌上徐工：右上角一个刷新按钮（取代原来的大查询按钮）
        actions: [
          IconButton(
            onPressed: _querying ? null : _openAddDialog,
            tooltip: '手动添加考试',
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            onPressed: _querying ? null : _query,
            tooltip: '刷新考试安排',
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
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
          : Stack(
                  children: [
                    Positioned.fill(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), // v1.7.1 统一页面边距：原 16
                        children: [
                          _buildSemesterRow(isDark),
                          const SizedBox(height: 16),
                          ..._buildBody(isDark),
                          const SizedBox(height: 20),
                          _buildJwglEntry(isDark),
                          const SizedBox(height: 8),
                          SiteLinksRow(onOpen: _openExternal),
                        ],
                      ),
                    ),
                    if (_querying)
                      Positioned.fill(child: LoadingOverlay(seconds: _seconds)),
                  ],
                ),
    );
  }

  /// 学期选择（点击弹出选择面板）
  Widget _buildSemesterRow(bool isDark) {
    return Material(
      color: context.cardColor,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: InkWell(
        onTap: _querying ? null : _pickSemester,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(
                color: context.borderColor),
          ),
          child: Row(
            children: [
              Icon(Icons.date_range_rounded,
                  size: 20,
                  color: isDark ? Colors.grey.shade400 : const Color(0xFF9CA3AF)),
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
                  size: 22,
                  color: isDark ? Colors.grey.shade400 : const Color(0xFF9CA3AF)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBody(bool isDark) {
    if (_errorText != null && _exams.isEmpty) {
      return [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_rounded,
                  size: 20, color: Color(0xFFEF4444)),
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
              TextButton(
                onPressed: _querying ? null : _query,
                child: const Text('重试',
                    style: TextStyle(fontSize: AppTheme.fontSmall)),
              ),
            ],
          ),
        ),
      ];
    }

    if (_exams.isEmpty) {
      return [
        _emptyState(isDark, Icons.event_busy_outlined,
            _semester == null ? '还没有查询结果，点右上角刷新开始查询' : '该学期暂无考试安排'),
      ];
    }

    return [
      // 仿掌上徐工：顶部一行小结（还剩几门）
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            '还剩 $_upcomingExamCount 门考试',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: AppTheme.fontSmall,
                color: isDark ? Colors.grey.shade400 : const Color(0xFF6B7280)),
          ),
        ),
      ),
      if (_semester != null)
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Row(
            children: [
              Text(
                _semester!,
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey.shade300 : const Color(0xFF4B5563),
                ),
              ),
              if (_fromCache) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Text(
                    _cacheUpdatedAt == null
                        ? '缓存'
                        : '缓存 ${_cacheUpdatedAt!.month}/${_cacheUpdatedAt!.day}',
                    style: const TextStyle(
                        fontSize: AppTheme.fontSmall,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB45309)),
                  ),
                ),
              ],
            ],
          ),
        ),
      for (final e in _exams)
        _ExamTile(exam: e, onDelete: () => _deleteExam(e)),
    ];
  }

  Widget _buildJwglEntry(bool isDark) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        onPressed: () => _openExternal(kJwglLoginUrl),
        icon: const Icon(Icons.open_in_new_rounded, size: 19),
        label: const Text('在教务系统查询',
            style: TextStyle(fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: isDark ? Colors.grey.shade300 : const Color(0xFF4B5563),
          side: BorderSide(
              color: isDark ? const Color(0xFF3A3A3A) : const Color(0xFFD1D5DB)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
        ),
      ),
    );
  }

  Widget _emptyState(bool isDark, IconData icon, String text) {
    return EmptyState(
      icon: icon,
      artVariant: EmptyArtVariant.calendar,
      message: text,
    );
  }

}

/// 单场考试卡片（版式仿掌上徐工）：
/// 第一行 = 课程名 + 地点 + 「补考」标记；第二行 = 时间 + 剩余天数。
class _ExamTile extends StatelessWidget {
  final Map<String, dynamic> exam;
  final VoidCallback? onDelete;

  const _ExamTile({required this.exam, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.grey.shade400 : const Color(0xFF6B7280);
    final name = (exam['name'] ?? '未知科目').toString();
    final startT = (exam['start_time'] ?? '').toString();
    final endT = (exam['end_time'] ?? '').toString();
    final rangeT = endT.isNotEmpty ? '$startT-$endT' : startT;
    final time = (exam['raw_time'] ?? '').toString().isNotEmpty
        ? exam['raw_time'].toString()
        : '${exam['date'] ?? ''} $rangeT'.trim();
    final classroom = (exam['classroom'] ?? '').toString();
    final teacher = (exam['teacher'] ?? '').toString();
    // 教务系统不给「补考」标志位，用课程名判断（补考科目名里带「补考」）。
    final isResit = name.contains('补考');
    final isManual = exam['source'] == ExamStorage.sourceManual;
    final days = _daysUntil(exam);
    // 2026-11-27 第 5 条：考完的（日期已过）画一道斜线并标「已完成」。
    // 只认日期，不认教务状态 —— 教务的状态列经常是空的，日期才是硬事实。
    final done = days != null && days < 0;

    final card = AppCard(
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
                Text(classroom,
                    style: TextStyle(fontSize: AppTheme.fontSmall, color: muted)),
              ],
              if (isResit) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: const Text('补考',
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFEF4444))),
                ),
              ],
              if (done) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: const Text('已完成',
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669))),
                ),
              ],
              if (isManual) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: const Text('手动',
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF2563EB))),
                ),
              ],
              if (isManual && onDelete != null)
                IconButton(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  tooltip: '删除此考试',
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                  color: muted,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 15, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(time,
                    style: TextStyle(fontSize: AppTheme.fontBody, color: muted)),
              ),
              if (days != null && days >= 0)
                Text('$days 天',
                    style: TextStyle(fontSize: AppTheme.fontBody, color: muted)),
            ],
          ),
          // 教师行预留固定高度槽位：有无教师都占同一行，避免卡片高低不齐。
          const SizedBox(height: 4),
          SizedBox(
            height: 20,
            child: teacher.isEmpty
                ? const SizedBox.shrink()
                : Row(
                    children: [
                      Icon(Icons.person_outline_rounded, size: 15, color: muted),
                      const SizedBox(width: 8),
                      Text(teacher,
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall, color: muted)),
                    ],
                  ),
          ),
        ],
      ),
    );
    if (!done) return card;
    // 斜线单独盖在卡片上（`AppCard` 自带外边距，所以不套 Positioned.fill
    // 到外层，而是按卡片自身尺寸画，线不会跑到两张卡之间）。
    return Stack(
      children: [
        Opacity(opacity: 0.66, child: card),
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
  int? _daysUntil(Map<String, dynamic> e) {
    final d = DateTime.tryParse((e['date'] ?? '').toString().trim());
    if (d == null) return null;
    final today = DateTime.now();
    return DateTime(d.year, d.month, d.day)
        .difference(DateTime(today.year, today.month, today.day))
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
