import '../course/move_mode.dart';
import '../course/course_actions.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/style_chrome.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/course_model.dart';
import '../../services/app_locale.dart';
import '../../services/course_storage.dart';
import '../../services/course_transfer_service.dart';
import '../../services/storage_service.dart';
import '../../services/timetable/timetable_models.dart';
import '../../widgets/coach_tip.dart';
import 'timetable_upload_page.dart';
import '../../services/widget_sync_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/course_background.dart';
import '../../widgets/course_display_scope.dart';
import '../../widgets/course_bg_color_picker.dart';
import 'course_bg_crop_page.dart';
import '../../widgets/course_grid_widgets.dart';
import '../../widgets/course_style_preview.dart';
import '../../widgets/course_scheme_picker.dart';
import '../../widgets/entry_dialog.dart';
import '../user/user_cards.dart';

part 'course_table_settings_rows.dart';
part 'course_table_settings_airy.dart';

enum _Section {
  layout('布局'),
  cards('课程卡'),
  colors('配色'),
  schemes('方案'),
  data('数据');

  const _Section(this.title);
  final String title;
}

/// 轻盈紫或试用整套方案时，外观调节先保留在预览中。其余沿用即时生效。
class CourseTableSettingsPage extends StatefulWidget {
  const CourseTableSettingsPage({
    super.key,
    required this.onAddCourse,
    required this.onEditTime,
    required this.onSyncTodos,
    required this.onClearAll,
    this.onTablesChanged,
  });

  /// 从应用设置进入时无需切换底部导航，课表即使隐藏也能改外观。
  const CourseTableSettingsPage.appearance({super.key})
      : onAddCourse = null,
        onEditTime = null,
        onSyncTodos = null,
        onClearAll = null,
        onTablesChanged = null;

  bool get appearanceOnly => onAddCourse == null;

  /// 添加课程（课表页弹添加表单）。
  final VoidCallback? onAddCourse;

  /// 调整上课时间（课表页的时间编辑弹窗）。
  final FutureOr<void> Function()? onEditTime;

  /// 同步今日课程到待办。
  final VoidCallback? onSyncTodos;

  /// 清空全部课程（课表页内部会二次确认）。
  final VoidCallback? onClearAll;

  /// 导入课表方案后通知课表页重新加载。
  final VoidCallback? onTablesChanged;

  @override
  State<CourseTableSettingsPage> createState() =>
      _CourseTableSettingsPageState();
}

class _CourseTableSettingsPageState extends State<CourseTableSettingsPage> {
  Map<String, dynamic> _display = CourseStorage.defaultDisplaySettings();

  /// 已忽略的冲突课程签名（v1.6.0：冲突弹窗里删掉的教务课，防同步复活）。
  List<String> _dropped = const <String>[];

  bool _loading = true;
  String _tableId = '';
  String _tableName = '';
  String? _boundPreset;
  Map<String, dynamic> _globalDisplay = {};
  Map<String, dynamic> _tableOverrides = {};
  Future<void> _displayWrites = Future.value();
  String? _activeSlider;

  Map<String, dynamic>? _beforePreview;
  CourseDisplay? _draft;
  CourseDisplay get _values => _draft ?? CourseStorage.display;
  AiryCoursePreset? _airyPreset;
  Set<String>? _draftKeys;
  bool _useAiryBackground = false;
  File? _draftImage;
  bool _onlyThisTable = false;
  bool _applyingPreview = false;

  bool get _hasTableAppearance =>
      _boundPreset != null || _tableOverrides.isNotEmpty;

  List<Course> _previewCourses = const [];
  List<CourseBlock> _previewBlocks = kDefaultCourseBlocks;
  int _previewWeek = 1;
  DateTime _previewMonday = CourseStorage.mondayOf(DateTime.now());
  int _previewToday = DateTime.now().weekday;

  final Set<String> _expanded = {
    'grid',
    'blocks',
    'dates',
    'display',
    'courses',
    'transfer',
    'presets'
  };
  bool _previewExpanded = true;
  Map<String, Map<String, dynamic>> _presets = {};
  _Section _tab = _Section.layout;

  Color get _selectionColor => context.tokens.isAiry
      ? context.tokens.actionInk
      : (context.isDark ? context.textPrimary : context.actionColor);
  bool get _showGridLines => _display['showGridLines'] != false;
  bool get _showOtherWeeks => _display['showOtherWeeks'] == true;
  String get _bgPath => (_display['backgroundImage'] ?? '').toString();

  bool _colorOpen = false;

  int? get _bgColor => (_display['backgroundColor'] as num?)?.toInt();
  bool get _hasBg => _bgPath.isNotEmpty && File(_bgPath).existsSync();

  /// 「进入 App 自动更新课表」。2026-10-13 起**默认关闭**（用户要求）。
  bool get _autoUpdateOnLaunch => _display['autoUpdateOnLaunch'] == true;

  // ---- 外观（v1.3.0：全部连续值，滑杆直调）----
  double get _gridLineWidth => _asDouble('gridLineWidth', 1.0);
  double get _gridLineDepth => _asDouble('gridLineDepth', 0.5);
  double get _blockRadius => _asDouble('blockRadius', 6);
  double get _blockPad => _asDouble('blockPad', 3.0);
  double get _blockMargin => _asDouble('blockMargin', 1.8);
  double get _blockOpacity => _asDouble('blockOpacity', 1.0);
  double get _blockBorderWidth => _asDouble('blockBorderWidth', 0.8);
  bool get _blockBorderDashed => _display['blockBorderDashed'] == true;
  double get _blockDashDensity => _asDouble('blockDashDensity', 1.0);

  /// 非本周课程颜色清淡度（v1.5.0：0.45~0.85，越大越淡）。
  double get _otherWeeksDim => _asDouble('otherWeeksDim', 0.75);

  // ---- 课表布局（v1.6.4，仿掌上徐工的「课表网格」组）----

  /// 课节高度：0 = 自动（按可用高度均分）。
  double get _rowHeight => _asDouble('rowHeight', 0);
  double get _timeColWidth => _asDouble('timeColWidth', 48);
  double get _dateRowHeight => _asDouble('dateRowHeight', 56);

  /// 显示周数（2026-11-04 用户 m19892 #4）。
  ///
  /// 原话：「默认的周数是 25 周，我目前没找到地方调？一般来说，我校每学期的
  /// 周数是 19-21 周。如果能对照校历自动匹配是最好，如果有些困难的话，
  /// 可以设置一个手动调整？」
  ///
  /// 校历接口没有稳定的周数来源（各校字段不统一），所以先给手动调节：
  /// 16~25 周，默认 20。硬上限仍是 [kMaxCourseWeeks]（周次解析要用它做越界保护），
  /// 这里只控制「网格页数 / 周次列表 / 表单 chip 到第几周为止」。
  int get _weekCount => _asDouble('weekCount', kDefaultWeekCount.toDouble())
      .round()
      .clamp(CourseStorage.minWeekCount, CourseStorage.maxWeekCount);
  bool get _showTeacherOnCard => _display['showTeacherOnCard'] != false;
  bool get _showClassroomOnCard => _display['showClassroomOnCard'] != false;
  bool get _hideSectionTime => _display['hideSectionTime'] == true;
  bool get _hideDateRow => _display['hideDateRow'] == true;

  double _asDouble(String k, double fallback) {
    final value = double.tryParse('${_display[k]}');
    return value != null && value.isFinite ? value : fallback;
  }

  /// 首次进入完整课表设置页时提示分享入口。
  bool _showExportTip = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reloadAppearance());
    unawaited(StorageService.loadGuideSeen('course_export').then((seen) {
      if (!mounted || seen || widget.appearanceOnly) return;
      setState(() => _showExportTip = true);
    }));
    // v1.6.0：已忽略的冲突课程（用于设置页的恢复入口）
    StorageService.loadDroppedCourseKeys().then((v) {
      if (mounted) setState(() => _dropped = v);
    });
  }

  Future<void> _reloadAppearance() async {
    final snapshot = await CourseStorage.loadActiveSnapshot();
    final global = await CourseStorage.loadDisplaySettings();
    final presets = await CourseStorage.loadAppearancePresets();
    final binding = await CourseStorage.loadTableAppearance(snapshot.active.id);
    final blocks = mergeCourseBlocks(await CourseStorage.loadTimeBlocks());
    final preset = presets[binding.name];
    final display =
        CourseStorage.resolveTableAppearance(global, preset, binding.overrides);
    final now = DateTime.now();
    final start =
        snapshot.semesterStart ?? CourseStorage.defaultSemesterStart(now);
    final week = CourseStorage.teachingWeek(now, start).clamp(1, 25);
    if (!mounted) return;
    CourseStorage.applyDisplayToCache(display);
    setState(() {
      _display = display;
      _globalDisplay = global;
      _tableId = snapshot.active.id;
      _tableName = snapshot.active.name;
      _boundPreset = preset == null ? null : binding.name;
      _tableOverrides = binding.overrides;
      _presets = presets;
      _previewCourses = snapshot.courses;
      _previewBlocks = blocks;
      _previewWeek = week;
      _previewMonday = start.add(Duration(days: (week - 1) * 7));
      _previewToday = now.weekday;
      _loading = false;
    });
  }

  Future<void> _editPreviewTime() async {
    await widget.onEditTime!();
    final blocks = mergeCourseBlocks(await CourseStorage.loadTimeBlocks());
    if (mounted) setState(() => _previewBlocks = blocks);
  }

  void _showDisplay(Map<String, dynamic> next) {
    if (_beforePreview != null && (AppTheme.isAiry || _draft != null)) {
      _draft = CourseDisplay.fromMap(next);
    } else {
      _draft = null;
      CourseStorage.applyDisplayToCache(next);
    }
    setState(() => _display = next);
  }

  Future<void> _persistDisplay(Set<String> keys) {
    final id = _tableId;
    final name = _boundPreset;
    final globalPatch = <String, dynamic>{};
    final localPatch = <String, dynamic>{};
    for (final key in keys) {
      final isAppearance = key == 'backgroundImage' ||
          CourseStorage.appearanceKeys.contains(key);
      if (_beforePreview != null &&
          (isAppearance || key == 'schemeUserPicked')) {
        continue;
      }
      (_hasTableAppearance && isAppearance ? localPatch : globalPatch)[key] =
          _display[key];
    }
    if (globalPatch.isEmpty && localPatch.isEmpty) return Future.value();
    if (_beforePreview case final before?) {
      _beforePreview = {...before, ...globalPatch};
      if (_draft != null) CourseStorage.applyDisplayToCache(_beforePreview!);
    }
    final global = _globalDisplay = {..._globalDisplay, ...globalPatch};
    final local = _tableOverrides = {..._tableOverrides, ...localPatch};
    final write = _displayWrites.then((_) async {
      if (globalPatch.isNotEmpty) {
        await CourseStorage.saveDisplaySettings(global);
      }
      if (localPatch.isNotEmpty) {
        await CourseStorage.saveTableAppearance(id, name, overrides: local);
      }
    });
    _displayWrites = write.catchError((Object error) {
      debugPrint('[CourseTableSettings] $error');
    });
    return write;
  }

  Future<void> _updateDisplay(Map<String, dynamic> patch,
      {bool confirmed = false}) async {
    if (!confirmed) _stageVisuals(patch.keys);
    _showDisplay({..._display, ...patch});
    try {
      await _persistDisplay(patch.keys.toSet());
    } catch (_) {
      if (mounted) _toast(S.tr('保存失败，请重试'));
      return;
    }
    if (_beforePreview == null &&
        !_hasTableAppearance &&
        patch.containsKey('scheme')) {
      unawaited(WidgetSyncService.syncTodayCourses());
    }
  }

  Future<void> _set(String key, Object? value) => _updateDisplay({key: value});

  void _liveSlider(String key, double value) {
    _activeSlider = key;
    _stageVisuals([key]);
    _showDisplay({..._display, key: value});
  }

  Future<void> _commitSliders() async {
    final key = _activeSlider;
    _activeSlider = null;
    if (key == null) return;
    try {
      await _persistDisplay({key});
    } catch (_) {
      if (mounted) _toast(S.tr('保存失败，请重试'));
    }
  }

  Future<void> _applyScheme(CourseColorScheme scheme) async {
    if (CourseColorScheme.parse(_display['scheme']) == scheme) return;
    await _updateDisplay({'scheme': scheme.name, 'schemeUserPicked': true});
  }

  void _selectPreviewScheme(CourseColorScheme scheme) {
    if (_applyingPreview) return;
    _draftKeys = null;
    _airyPreset = null;
    if (_beforePreview == null) {
      _onlyThisTable = AppTheme.isAiry || _hasTableAppearance;
    }
    final before = _beforePreview ??= Map<String, dynamic>.of(_display);
    _previewExpanded = true;
    _activeSlider = null;
    _removeDraftImage();
    _showDisplay(CourseStorage.applyAppearance(
        before, CourseStorage.builtInAppearance(scheme)));
  }

  void _cancelPreview() {
    final before = _beforePreview;
    if (before == null || _applyingPreview) return;
    _beforePreview = null;
    _draftKeys = null;
    _airyPreset = null;
    _activeSlider = null;
    _removeDraftImage();
    _showDisplay(before);
  }

  void _removeDraftImage({String? keep}) {
    final image = _draftImage;
    _draftImage = null;
    if (image == null || image.path == keep) return;
    unawaited(image.delete().then<void>((_) {}, onError: (Object error) {
      debugPrint('[CourseTableSettings] Preview image cleanup: $error');
    }));
  }

  Future<void> _applyPreview() async {
    if (_beforePreview == null || _applyingPreview) return;
    final appearance = CourseStorage.localAppearanceOf(_display);
    final keys = _draftKeys;
    if (keys != null) appearance.removeWhere((key, _) => !keys.contains(key));
    final id = _tableId;
    final onlyThisTable = _onlyThisTable;
    setState(() => _applyingPreview = true);
    try {
      await _displayWrites;
      if (onlyThisTable) {
        await CourseStorage.saveTableAppearance(
            id, keys == null ? null : _boundPreset,
            overrides: {if (keys != null) ..._tableOverrides, ...appearance});
      } else {
        // 只微调卡片时不写入“已主动选择配色”的迁移标记。
        final global = keys != null && !keys.contains('scheme')
            ? {..._globalDisplay, ...appearance}
            : CourseStorage.applyAppearance(_globalDisplay, appearance);
        await CourseStorage.saveDisplaySettings(global);
        if (_hasTableAppearance) {
          if (keys == null) {
            await CourseStorage.saveTableAppearance(id, null);
          } else {
            await CourseStorage.saveTableAppearance(id, _boundPreset,
                overrides: {..._tableOverrides, ...appearance});
          }
        }
      }
      _removeDraftImage(keep: appearance['backgroundImage'] as String?);
      _beforePreview = null;
      _draftKeys = null;
      _airyPreset = null;
      _draft = null;
      _activeSlider = null;
      if (!mounted) return;
      await _reloadAppearance();
      if (!onlyThisTable) unawaited(WidgetSyncService.syncTodayCourses());
      if (mounted) _toast(S.tr('已应用课表外观'));
    } catch (error) {
      debugPrint('[CourseTableSettings] Apply preview: $error');
      if (mounted) _toast(S.tr('保存失败，请重试'));
    } finally {
      if (mounted) setState(() => _applyingPreview = false);
    }
  }

  bool _canManageAppearance() {
    if (_beforePreview == null) return true;
    _toast(S.tr('请先应用或取消外观预览'));
    return false;
  }

  @override
  void dispose() {
    if (_beforePreview case final before?) {
      if (_draft == null) CourseStorage.applyDisplayToCache(before);
      if (!_applyingPreview) _removeDraftImage();
    }
    super.dispose();
  }

  static const _backgroundKeys = {
    'backgroundImage',
    'backgroundColor',
    'gradientEnd',
    'bgGradient',
    'bgGradientStrength',
    'bgGradientStyle',
    'backgroundDim',
  };
  static const _dateKeys = {
    'compactHeader',
    'todayLast',
    'dateRowHeight',
    'hideDateRow',
    'highlightToday'
  };
  static const _gridKeys = {
    'showGridLines',
    'gridLineWidth',
    'gridLineDepth',
    'showOtherWeeks',
    'otherWeeksDim',
    'rowHeight',
    'timeColWidth',
    'hideSectionTime',
  };

  Future<T?> _appearanceDialog<T>(
    String title,
    WidgetBuilder content,
    List<Widget> Function(BuildContext) actions,
  ) {
    return showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.radiusLgAll,
          side: BorderSide(color: ctx.borderColor),
        ),
        title: Row(
          children: [
            Expanded(
                child: Text(S.tr(title),
                    style: const TextStyle(fontSize: AppTheme.fontTitle))),
            IconButton(
              tooltip: S.tr('关闭'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        scrollable: true,
        content: content(ctx),
        actions: actions(ctx),
      ),
    );
  }

  Future<bool> _confirmAppearance(
      String title, String message, String button) async {
    return await _appearanceDialog<bool>(
          title,
          (_) => Text(message),
          (ctx) => [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: Text(S.tr('取消'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(S.tr(button))),
          ],
        ) ==
        true;
  }

  Future<void> _applyAppearancePreset(String name,
      {bool bindToTable = false}) async {
    if (!_canManageAppearance()) return;
    final preset = _presets[name];
    if (preset == null) return;
    final color = preset['backgroundColor'];
    final asset = preset['backgroundImage'];
    final path = asset is String ? asset : '';
    final hasImage = path.isNotEmpty && File(path).existsSync();
    var applyBackground =
        hasImage || color is num || preset['backgroundImage'] == '';
    final hasBackgroundSettings = applyBackground;
    final confirmed = await _appearanceDialog<bool>(
      bindToTable ? '绑定课表外观' : '应用外观方案',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (bindToTable) Text(_tableName),
            const SizedBox(height: AppTheme.gapSm),
            if (preset.containsKey('scheme'))
              Text(S.trArgs('配色 · {name}',
                  {'name': CourseColorScheme.parse(preset['scheme']).label})),
            if (preset.containsKey('showGridLines'))
              Text(S.tr(
                  preset['showGridLines'] == false ? '网格线 · 隐藏' : '网格线 · 显示')),
            if (preset['dateRowHeight'] case final num height)
              Text(S.trArgs('日期栏 · {n} dp', {'n': height.round()})),
            if (hasBackgroundSettings)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(S.tr('同时应用背景')),
                subtitle: Text(S.tr(hasImage
                    ? '背景图'
                    : color is num
                        ? '背景色'
                        : '默认背景')),
                secondary: hasImage
                    ? Image.file(File(path),
                        width: 32, height: 32, fit: BoxFit.cover)
                    : color is num
                        ? Icon(Icons.circle,
                            color: Color(color.toInt()), size: 20)
                        : null,
                value: applyBackground,
                onChanged: (value) =>
                    refresh(() => applyBackground = value == true),
              ),
          ],
        ),
      ),
      (ctx) => [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(S.tr('取消'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(S.tr('应用'))),
      ],
    );
    if (confirmed != true || !mounted) return;
    if (bindToTable) {
      final overrides = applyBackground
          ? <String, dynamic>{}
          : <String, dynamic>{
              for (final key in _backgroundKeys)
                if (_display.containsKey(key)) key: _display[key],
            };
      await _setBinding(name, overrides: overrides);
      return;
    }
    final patch = Map<String, dynamic>.of(preset);
    if (!applyBackground) {
      patch.removeWhere((key, _) => _backgroundKeys.contains(key));
    } else if (path.isNotEmpty && !hasImage) {
      patch.remove('backgroundImage');
    }
    final next = CourseStorage.applyAppearance(_display, patch);
    await _updateDisplay({
      for (final key in patch.keys)
        if (next.containsKey(key)) key: next[key],
      if (patch.containsKey('backgroundColor') ||
          patch.containsKey('backgroundImage'))
        'backgroundImage': next['backgroundImage'],
      'schemeUserPicked': true,
    }, confirmed: true);
  }

  Future<void> _setBinding(String? name,
      {Map<String, dynamic> overrides = const {}}) async {
    await _displayWrites;
    await CourseStorage.saveTableAppearance(_tableId, name,
        overrides: overrides);
    await _reloadAppearance();
  }

  Future<void> _selectTableAppearance() async {
    if (!_canManageAppearance()) return;
    final selection = await _appearanceDialog<String>(
      '当前课表外观',
      (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(S.tr('跟随全局外观')),
            trailing:
                !_hasTableAppearance ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(ctx, ''),
          ),
          for (final name in _presets.keys)
            ListTile(
              title: Text(name),
              trailing:
                  _boundPreset == name ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, name),
            ),
        ],
      ),
      (_) => [],
    );
    if (selection == null || !mounted || selection == _boundPreset) return;
    if (selection.isEmpty) {
      await _setBinding(null);
    } else {
      await _applyAppearancePreset(selection, bindToTable: true);
    }
  }

  Future<void> _saveAppearancePreset({String? rename, String? copyOf}) async {
    if (!_canManageAppearance()) return;
    var input = rename ?? S.trArgs('我的方案 {n}', {'n': _presets.length + 1});
    final name = await _appearanceDialog<String>(
      rename != null
          ? '重命名方案'
          : copyOf != null
              ? '另存为'
              : '保存外观方案',
      (_) => TextFormField(
        initialValue: input,
        autofocus: true,
        maxLength: 24,
        onChanged: (value) => input = value,
        decoration: InputDecoration(labelText: S.tr('方案名称')),
      ),
      (ctx) => [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(S.tr('取消'))),
        FilledButton(
          onPressed: () {
            final value = input.trim();
            if (value.isNotEmpty) Navigator.pop(ctx, value);
          },
          child: Text(S.tr('保存')),
        ),
      ],
    );
    if (name == null || !mounted || name == rename) return;
    if (_presets.containsKey(name)) {
      if (rename != null) {
        _toast(S.tr('已有同名方案，请使用其他名称'));
        return;
      }
      final replace = await _confirmAppearance(
        '覆盖同名方案',
        S.trArgs('将用当前外观替换「{name}」。', {'name': name}),
        '覆盖',
      );
      if (!replace || !mounted) return;
    }
    await _displayWrites;
    final next = <String, Map<String, dynamic>>{
      ..._presets,
      name: _presets[rename ?? copyOf] ??
          CourseStorage.localAppearanceOf(_display),
    };
    if (rename != null) {
      await CourseStorage.saveAppearancePresets(next);
      await CourseStorage.renameAppearanceBinding(rename, name);
      next.remove(rename);
    }
    await CourseStorage.saveAppearancePresets(next);
    await _reloadAppearance();
    if (mounted) _toast(S.trArgs('已保存外观方案「{name}」', {'name': name}));
  }

  Future<void> _deleteAppearancePreset(String name) async {
    if (!_canManageAppearance()) return;
    final yes = await _confirmAppearance(
      '删除外观方案',
      S.trArgs('删除「{name}」后，使用它的课表会恢复全局外观。', {'name': name}),
      '删除',
    );
    if (!yes || !mounted) return;
    await _displayWrites;
    await CourseStorage.renameAppearanceBinding(name, null);
    final next = <String, Map<String, dynamic>>{..._presets}..remove(name);
    await CourseStorage.saveAppearancePresets(next);
    await _reloadAppearance();
    if (mounted) _toast(S.trArgs('已删除「{name}」', {'name': name}));
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content:
            Text(msg, style: const TextStyle(fontSize: AppTheme.fontSmall)),
        duration: const Duration(seconds: 2),
      ));
  }

  /// 导出「完整方案」：课表 + 外观 + 已存外观方案，一个文件全带走。
  /// 只导出课表（不含外观）。
  Future<void> _exportTablesOnly() async {
    try {
      final count = await CourseTransferService.exportTables();
      _toast(S.trArgs('已准备 {n} 份课表，选择保存位置', {'n': count}));
    } catch (e) {
      debugPrint('[CourseTableSettings] 导出课表失败: $e');
      _toast(S.trArgs('导出失败：{e}', {'e': e}));
    }
  }

  /// 只导出外观（不含课表）。
  Future<void> _exportAppearanceOnly() async {
    try {
      final n = await CourseTransferService.exportAppearance();
      _toast(n > 0
          ? S.trArgs('已准备外观方案（{n} 项设置），选择保存位置', {'n': n})
          : S.tr('已准备外观方案，选择保存位置'));
    } catch (e) {
      debugPrint('[CourseTableSettings] 导出外观失败: $e');
      _toast(S.trArgs('导出失败：{e}', {'e': e}));
    }
  }

  /// 导出「整体方案」：课表 + 当前外观 + 已存外观方案，一个文件全带走。
  ///
  /// `CourseTransferService.exportBundle()` 一直存在但**全仓没有调用点**
  /// （只有 `importBundle()` 被「导入方案」用着），所以「完整方案」这个名字
  /// 此前只能导不能出。用户 m06905 第 2 条要的三选里补上它。
  Future<void> _exportBundle() async {
    try {
      final n = await CourseTransferService.exportBundle();
      _toast(S.trArgs('已准备整体方案（{n} 份课表 + 外观），选择保存位置', {'n': n}));
    } catch (e) {
      debugPrint('[CourseTableSettings] 导出整体方案失败: $e');
      _toast(S.trArgs('导出失败：{e}', {'e': e}));
    }
  }

  /// 导入「完整方案」；也兼容只有课表的旧文件。
  Future<void> _importBundle() async {
    if (!_canManageAppearance()) return;
    try {
      final r = await CourseTransferService.importBundle();
      // 2026-11-04（用户 m20455 #3）：仅外观的文件没有课表，但依然是成功的导入。
      if (r.tables <= 0 && !r.appearance) return;
      await _reloadAppearance();
      if (!mounted) return;
      _toast(r.tables <= 0
          ? S.tr('已导入外观设置')
          : (r.appearance
              ? S.trArgs('已导入 {n} 份课表与外观设置', {'n': r.tables})
              : S.trArgs('已导入 {n} 份课表（文件里没有外观设置）', {'n': r.tables})));
      widget.onTablesChanged?.call();
    } catch (e) {
      debugPrint('[CourseTableSettings] 导入完整方案失败: $e');
      _toast(S.tr('导入失败，请确认文件来自掌上锡院'));
    }
  }

  /// 选一张图作为课表背景。
  ///
  /// image_picker 返回的是**临时缓存路径**，系统随时可能清掉，直接存会导致
  /// 背景图「过几天就丢」→ 这里把图片拷贝到应用文档目录持久化。
  Future<void> _pickBackground() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    // 先框选：拖动/缩放定位，确定后按框裁出来（2026-10-26 用户要求）
    if (!mounted) return;
    final croppedPath = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CourseBgCropPage(sourcePath: picked.path),
      ),
    );
    if (croppedPath == null) return; // 用户取消
    if (!mounted) return;

    File? image;
    try {
      final docs = await getApplicationDocumentsDirectory();
      // 使用独立文件，让图片缓存和已保存方案各自指向正确的照片。
      image = File(
          '${docs.path}/course_background_${DateTime.now().microsecondsSinceEpoch}.png');
      final source = File(croppedPath);
      if (await source.length() == 0) throw FileSystemException('背景图为空');
      await source.copy(image.path);
      if (!mounted) {
        await image.delete();
        return;
      }
      _stageVisuals(['backgroundImage', 'backgroundColor']);
      if (_beforePreview != null) {
        _removeDraftImage();
        _draftImage = image;
      }
      _showDisplay({
        ..._display,
        'backgroundImage': image.path,
        'backgroundColor': null
      });
      await _persistDisplay({'backgroundImage', 'backgroundColor'});
      if (mounted && _beforePreview == null) {
        _toast(S.tr('背景图已设置，上方预览可见'));
      }
    } catch (_) {
      if (image != null && await image.exists()) await image.delete();
      if (mounted) {
        if (_beforePreview == null) await _reloadAppearance();
        _toast(S.tr('设置失败，请重试'));
      }
    } finally {
      try {
        await File(croppedPath).delete();
      } on FileSystemException {
        // 系统会清理临时裁剪文件。
      }
    }
  }

  Future<void> _commitBackgroundColor() async {
    try {
      await _persistDisplay(
          {'backgroundColor', 'gradientEnd', 'backgroundImage'});
    } catch (_) {
      if (mounted) _toast(S.tr('保存失败，请重试'));
    }
  }

  Future<void> _clearBackground() async {
    await _set('backgroundImage', '');
    if (mounted && _beforePreview == null) _toast(S.tr('已清除背景图'));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PopScope(
          canPop: !_applyingPreview,
          child: AbsorbPointer(
            absorbing: _applyingPreview,
            child: StyledPageScaffold(
              appBar: AppBar(
                title: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                        widget.appearanceOnly
                            ? S.t('item_course_style')
                            : S.tr('课表设置'),
                        style: const TextStyle(
                            fontSize: AppTheme.fontHeading,
                            fontWeight: FontWeight.w600))),
                // 用户 m06905 第 2 条：右上角导出按钮，向左下方弹三种导出方式。
                // 页内「完整方案」板块原样保留，两处入口等价（用户要求「做好适配」）。
                actions: [
                  if (_tab != _Section.data &&
                      context.tokens.isAiry &&
                      !_loading)
                    Tooltip(
                      message: S.tr('整表对照'),
                      excludeFromSemantics: true,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          foregroundColor: context.actionColor,
                        ),
                        onPressed: _compareWeek,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 70),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(S.tr('整表对照')),
                          ),
                        ),
                      ),
                    ),
                  if (_tab != _Section.data)
                    IconButton(
                      tooltip: S.tr(_previewExpanded ? '收起预览' : '展开预览'),
                      icon: Icon(_previewExpanded
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () =>
                          setState(() => _previewExpanded = !_previewExpanded),
                    ),
                  if (!widget.appearanceOnly)
                    PopupMenuButton<_ExportKind>(
                      tooltip: S.tr('导出方案'),
                      icon: const Icon(Icons.ios_share_rounded),
                      // under = 菜单挂在按钮下方、右边缘对齐 → 视觉上向左下方展开
                      position: PopupMenuPosition.under,
                      onSelected: (kind) {
                        switch (kind) {
                          case _ExportKind.tables:
                            _exportTablesOnly();
                          case _ExportKind.appearance:
                            _exportAppearanceOnly();
                          case _ExportKind.all:
                            _exportBundle();
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: _ExportKind.tables,
                          child: Text(S.tr('导出课程方案')),
                        ),
                        PopupMenuItem(
                          value: _ExportKind.appearance,
                          child: Text(S.tr('导出个性化外观方案')),
                        ),
                        PopupMenuItem(
                          value: _ExportKind.all,
                          child: Text(S.tr('导出课表整体方案')),
                        ),
                      ],
                    ),
                  const SizedBox(width: 4),
                ],
              ),
              bottomNavigationBar:
                  _beforePreview == null ? null : _buildApplyBar(),
              body: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.5))
                  : SafeArea(
                      top: false,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final previewHeight =
                              (constraints.maxHeight * .27).clamp(0.0, 202.0);
                          return Column(
                            children: [
                              if (_tab != _Section.data && _previewExpanded)
                                _weekPreview(previewHeight),
                              _buildSettingsNav(),
                              Expanded(
                                child: ListView(
                                  key: PageStorageKey(
                                      'course-settings-tab-$_tab'),
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 12, 16, 24),
                                  children: _sectionItems(),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ),
        ),
        if (_showExportTip)
          CoachTipOverlay(
            top: MediaQuery.of(context).padding.top + kToolbarHeight + 6,
            arrowRightInset: 26,
            title: S.tr('这里能把课表分享出去'),
            message: S.tr('导出成方案发给同学，对方在「导入课表 → 掌上锡院专属方案」里'
                '选一下就能用；上传到班级课表还能让同班同学搜到。'),
            onDismissed: _dismissExportTip,
          ),
      ],
    );
  }

  List<Widget> _sectionItems() => switch (_tab) {
        _Section.layout => _layoutItems(),
        _Section.cards => _cardItems(),
        _Section.colors => _colorItems(),
        _Section.schemes => _schemeItems(),
        _Section.data => _dataItems(),
      };

  Widget _resetGroup() => _actionTile(
        icon: Icons.restore_rounded,
        title: S.tr('恢复本组默认设置'),
        onTap: () => _resetDisplaySettings(keys: _appearanceGroupKeys),
      );

  List<Widget> _layoutItems() => [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: userCard(context, padding: EdgeInsets.zero, child: _actionTile(
            icon: Icons.edit_calendar_outlined, title: '调课方式',
            onTap: () => chooseMoveMode(context, settings: true),
          )),
        ),
        _collapsible(
          key: 'grid',
          icon: Icons.grid_on_rounded,
          title: S.tr('网格与显示'),
          children: [
            _switchTile(
              icon: Icons.grid_on_rounded,
              title: S.tr('显示网格线'),
              value: _showGridLines,
              onChanged: (v) => _set('showGridLines', v),
            ),
            if (_showGridLines)
              _sliderTile(
                icon: Icons.line_weight_rounded,
                title: S.tr('网格线粗细'),
                value: _gridLineWidth,
                min: 0.5,
                max: 2.5,
                divisions: 20,
                format: (v) => '${v.toStringAsFixed(1)}px',
                onChanged: (v) => _liveSlider('gridLineWidth', v),
                onChangeEnd: _commitSliders,
              ),
            if (_showGridLines)
              _sliderTile(
                icon: Icons.opacity_rounded,
                title: S.tr('网格线深浅'),
                value: _gridLineDepth,
                min: 0,
                max: 1,
                divisions: 20,
                format: (v) => '${(v * 100).round()}%',
                onChanged: (v) => _liveSlider('gridLineDepth', v),
                onChangeEnd: _commitSliders,
              ),
            _switchTile(
              icon: Icons.calendar_view_week_rounded,
              title: S.tr('显示非本周课程'),
              value: _showOtherWeeks,
              onChanged: (v) => _set('showOtherWeeks', v),
            ),
            if (_showOtherWeeks)
              _sliderTile(
                icon: Icons.opacity_rounded,
                // v1.6.9：非本周课程统一转成**淡灰**（保留各课原色明暗差异），
                // 这根滑杆控制整体灰的深浅 —— 越大越淡。
                title: S.tr('非本周课程淡化'),
                value: _otherWeeksDim,
                min: 0.5,
                max: 0.85,
                divisions: 7,
                format: (v) => '${(v * 100).round()}%',
                // 开关关着时置灰（与「显示网格线」↔粗细/深浅同一模式）
                onChanged: (v) => _liveSlider('otherWeeksDim', v),
                onChangeEnd: _commitSliders,
              ),
            // v1.6.0：冲突弹窗里删掉的教务课在这里恢复
            if (_dropped.isNotEmpty) ...[
              Divider(height: 1, color: context.borderColor),
              _entryTile(
                icon: Icons.delete_sweep_rounded,
                title: S.tr('已忽略的冲突课程'),
                value: S.trArgs('{n} 门', {'n': _dropped.length}),
                onTap: _showRestoreDialog,
              ),
            ],
          ],
        ),
        // v1.6.4：「课表布局」（仿掌上徐工的「课表网格」组）——
        // 课节高度与左侧时间列。
        _collapsible(
          key: 'layout',
          icon: Icons.dashboard_customize_rounded,
          title: S.tr('节次与时间'),
          advanced: true,
          children: [
            _sliderTile(
              icon: Icons.height_rounded,
              title: S.tr('课节高度'),
              value: _rowHeight,
              min: 0,
              max: 120,
              divisions: 120,
              // 0 = 自动：按屏幕可用高度均分（默认，与改造前一致）
              format: (v) => v <= 0 ? S.tr('自动') : '${v.round()}',
              onChanged: (v) => _liveSlider('rowHeight', v),
              onChangeEnd: _commitSliders,
            ),
            _switchTile(
              icon: Icons.schedule_rounded,
              title: S.tr('隐藏节次时间'),
              value: _hideSectionTime,
              onChanged: (v) => _set('hideSectionTime', v),
            ),
            if (!_hideSectionTime)
              _sliderTile(
                icon: Icons.view_sidebar_rounded,
                title: S.tr('时间列宽度'),
                value: _timeColWidth,
                min: 28,
                max: 72,
                divisions: 22,
                format: (v) => '${v.round()}',
                // 「隐藏节次时间」开着时时间列不存在 → 置灰
                onChanged: (v) => _liveSlider('timeColWidth', v),
                onChangeEnd: _commitSliders,
              ),
            _sliderTile(
              icon: Icons.date_range_rounded,
              title: S.tr('显示周数'),
              value: _weekCount.toDouble(),
              min: CourseStorage.minWeekCount.toDouble(),
              max: CourseStorage.maxWeekCount.toDouble(),
              divisions:
                  CourseStorage.maxWeekCount - CourseStorage.minWeekCount,
              format: (v) => S.trArgs('{n} 周', {'n': v.round()}),
              onChanged: (v) => _liveSlider('weekCount', v.roundToDouble()),
              onChangeEnd: () async {
                await _commitSliders();
                // 周数变了，桌面组件里「今天第几周」与课程可见性
                // 都要跟着重算一次。
                unawaited(WidgetSyncService.syncTodayCourses());
              },
            ),
          ],
        ),
        _collapsible(
          key: 'dates',
          icon: Icons.calendar_today_rounded,
          title: S.tr('日期与今天'),
          children: [
            _switchTile(
              icon: Icons.view_agenda_outlined,
              title: S.tr('简洁表头'),
              value: _values.compactHeader,
              onChanged: (v) => _set('compactHeader', v),
            ),
            _switchTile(
              icon: Icons.last_page_rounded,
              title: S.tr('今天排在最后'),
              value: _values.todayLast,
              onChanged: (v) => _set('todayLast', v),
            ),
            _sliderTile(
              icon: Icons.calendar_today_rounded,
              title: S.tr('日期栏高度'),
              value: _dateRowHeight,
              min: 36,
              max: 88,
              divisions: 26,
              format: (v) => '${v.round()}',
              onChanged: (v) => _liveSlider('dateRowHeight', v),
              onChangeEnd: _commitSliders,
            ),
            _switchTile(
              icon: Icons.today_rounded,
              title: S.tr('隐藏日期'),
              value: _hideDateRow,
              onChanged: (v) => _set('hideDateRow', v),
            ),
            _switchTile(
              icon: Icons.highlight_rounded,
              title: S.tr('高亮今天列'),
              value: _display['highlightToday'] != false,
              onChanged: (v) => _set('highlightToday', v),
            ),
          ],
        ),

        _resetGroup(),
      ];

  List<Widget> _cardItems() => [
        _collapsible(
          key: 'blocks',
          icon: Icons.crop_square_rounded,
          title: S.tr('形状与间距'),
          children: [
            _switchTile(
              icon: Icons.text_format_rounded,
              title: S.tr('彩色白字卡'),
              value: _values.chalkCards,
              onChanged: (v) => _set('chalkCards', v),
            ),
            _switchTile(
              icon: Icons.label_outline_rounded,
              title: S.tr('单双周与非本周标签'),
              value: _values.weekLabels,
              onChanged: (v) => _set('weekLabels', v),
            ),
            _sliderTile(
              icon: Icons.rounded_corner_rounded,
              title: S.tr('圆角'),
              value: _blockRadius,
              min: 0,
              max: 24,
              divisions: 24,
              format: (v) => '${v.round()}px',
              onChanged: (v) => _liveSlider('blockRadius', v),
              onChangeEnd: _commitSliders,
            ),
            _sliderTile(
              icon: Icons.padding_rounded,
              title: S.tr('内边距'),
              value: _blockPad,
              min: 0,
              max: 8,
              divisions: 16,
              format: (v) => '${_fmtNum(v)}px',
              onChanged: (v) => _liveSlider('blockPad', v),
              onChangeEnd: _commitSliders,
            ),
            _sliderTile(
              icon: Icons.space_bar_rounded,
              title: S.tr('块间距'),
              value: _blockMargin,
              min: 0,
              max: 6,
              divisions: 12,
              format: (v) => '${_fmtNum(v)}px',
              onChanged: (v) => _liveSlider('blockMargin', v),
              onChangeEnd: _commitSliders,
            ),
            _sliderTile(
              icon: Icons.gradient_rounded,
              title: S.tr('不透明度'),
              value: _blockOpacity,
              min: 0.35,
              max: 1,
              divisions: 13,
              format: (v) => '${(v * 100).round()}%',
              onChanged: (v) => _liveSlider('blockOpacity', v),
              onChangeEnd: _commitSliders,
            ),
          ],
        ),
        // 边框/虚线单独成组并默认折叠：它们属于「调细节」，
        // 不该和圆角、间距抢同一屏。
        _collapsible(
          key: 'border',
          icon: Icons.border_style_rounded,
          title: S.tr('边框与虚线'),
          advanced: true,
          children: [
            _sliderTile(
              icon: Icons.border_style_rounded,
              title: S.tr('边框粗细'),
              value: _blockBorderWidth,
              min: 0,
              max: 2,
              divisions: 20,
              format: (v) => v < 0.05 ? S.tr('无') : '${v.toStringAsFixed(1)}px',
              onChanged: (v) => _liveSlider('blockBorderWidth', v),
              onChangeEnd: _commitSliders,
            ),
            _switchTile(
              icon: Icons.more_horiz_rounded,
              title: S.tr('虚线边框'),
              value: _blockBorderDashed,
              enabled: _blockBorderWidth > 0.05,
              onChanged: (v) => _set('blockBorderDashed', v),
            ),
            _sliderTile(
              icon: Icons.density_small_rounded,
              title: S.tr('虚线密度'),
              value: _blockDashDensity,
              min: 0.5,
              max: 2,
              divisions: 15,
              format: (v) => '${v.toStringAsFixed(1)}×',
              enabled: _blockBorderWidth > 0.05 && _blockBorderDashed,
              onChanged: (v) => _liveSlider('blockDashDensity', v),
              onChangeEnd: _commitSliders,
            ),
          ],
        ),
        _collapsible(
          key: 'card',
          advanced: true,
          icon: Icons.view_agenda_outlined,
          title: S.tr('课程卡内容'),
          children: [
            _switchTile(
              icon: Icons.title_rounded,
              title: S.tr('显示课程名'),
              value: _display['showNameOnCard'] != false,
              onChanged: (v) => _set('showNameOnCard', v),
            ),
            _switchTile(
              icon: Icons.person_outline_rounded,
              title: S.tr('显示任课老师'),
              value: _showTeacherOnCard,
              onChanged: (v) => _set('showTeacherOnCard', v),
            ),
            _switchTile(
              icon: Icons.meeting_room_outlined,
              title: S.tr('显示教室'),
              value: _showClassroomOnCard,
              onChanged: (v) => _set('showClassroomOnCard', v),
            ),
            _sliderTile(
              icon: Icons.format_size_rounded,
              title: S.tr('课程卡字号'),
              value: _values.cardFontScale,
              min: 0.85,
              max: 1.3,
              divisions: 9,
              format: (v) => '${(v * 100).round()}%',
              onChanged: (v) => _liveSlider('cardFontScale', v),
              onChangeEnd: _commitSliders,
            ),
            if (_display['showNameOnCard'] != false)
              _choiceRow<int>(
                icon: Icons.notes_rounded,
                title: S.tr('课程名最大行数'),
                value: _values.cardMaxLines,
                options: const [
                  (1, '1 行'),
                  (2, '2 行'),
                  (3, '3 行'),
                ],
                onChanged: (v) => _set('cardMaxLines', v),
              ),
            _choiceRow<String>(
              icon: Icons.short_text_rounded,
              title: S.tr('超出宽度时'),
              value: _values.cardOverflow,
              options: const [
                ('ellipsis', '省略号'),
                ('clip', '直接裁剪'),
                ('fade', '渐隐'),
              ],
              onChanged: (v) => _set('cardOverflow', v),
            ),
            if (_display['showNameOnCard'] != false && _showClassroomOnCard)
              _choiceRow<String>(
                icon: Icons.low_priority_rounded,
                title: S.tr('空间不足时优先显示'),
                value: _values.classroomFirstOnCard
                    ? 'classroom'
                    : 'name',
                options: const [('name', '课程名'), ('classroom', '教室')],
                onChanged: (value) => _set('cardPriority', value),
              ),
            if ([
                  _display['showNameOnCard'] != false,
                  _showClassroomOnCard,
                  _showTeacherOnCard,
                ].where((visible) => visible).length >
                1)
              _cardOrderTile(),
          ],
        ),

        _resetGroup(),
      ];

  List<Widget> _colorItems() => [
        _collapsible(
          key: 'display',
          icon: Icons.wallpaper_rounded,
          title: S.tr('配色和背景'),
          children: [
            _schemeTile(),
            _imageTile(),
            if (_hasBg) _imageIntensityTile(),
            _colorTile(),
          ],
        ),
        _resetGroup(),
      ];

  List<Widget> _schemeItems() => [
        _buildSchemeChoices(),
        if (_beforePreview == null) ...[
          _appearanceScopeCard(),
          _appearancePresetCard(),
        ] else
          _scopePicker(),
        if (_beforePreview == null)
          userCard(
            context,
            padding: EdgeInsets.zero,
            child: _actionTile(
              icon: Icons.settings_backup_restore_rounded,
              title: S.tr('恢复默认外观'),
              onTap: _resetDisplaySettings,
            ),
          ),
      ];

  List<Widget> _dataItems() => [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: userCard(
            context,
            padding: EdgeInsets.zero,
            child: _switchTile(
              icon: Icons.sync_rounded,
              title: S.tr('进入 App 自动更新课表'),
              value: _autoUpdateOnLaunch,
              onChanged: (v) => _set('autoUpdateOnLaunch', v),
            ),
          ),
        ),
        _collapsible(
          key: 'courses',
          icon: Icons.playlist_add_check_rounded,
          title: S.tr('课程管理'),
          children: [
            _actionTile(
              icon: Icons.add_circle_outline_rounded,
              title: S.tr('添加课程'),
              // v1.1.1：不再自动返回课表（用户反馈「点设置就跳回主页」很突兀）
              onTap: widget.onAddCourse!,
            ),
            _actionTile(icon:Icons.history,title:S.tr('课表历史与同步变动'),onTap:()async{if(await courseHistory(context)&&mounted)widget.onTablesChanged?.call();}),
            _actionTile(
              icon: Icons.schedule_rounded,
              title: S.tr('调整上课时间'),
              onTap: _editPreviewTime,
            ),
            _actionTile(
              icon: Icons.playlist_add_check_rounded,
              title: S.tr('同步今日课程到待办'),
              onTap: widget.onSyncTodos!,
            ),
            _actionTile(
              icon: Icons.delete_sweep_rounded,
              title: S.tr('清空全部课程'),
              danger: true,
              onTap: widget.onClearAll!,
            ),
          ],
        ),
        // 2026-11-04（用户 m20128 #2）：**课表方案与外观方案合并成一份**。
        // 原先是两组、两个文件、两次操作，各带走一半 —— 用户换手机
        // 得导两次，还容易只导一半。现在统一到「完整方案」：一个文件
        // 同时带课表、当前外观、已存外观方案。
        _collapsible(
          key: 'transfer',
          icon: Icons.swap_vert_rounded,
          title: S.tr('完整方案（课表 + 外观）'),
          children: [
            _actionTile(
              icon: Icons.cloud_upload_outlined,
              title: S.tr('上传至班级课表'),
              onTap: _openUploadToClass,
            ),
            // 2026-11-04（用户 m20455 #3）：「导出方案功能改为
            // 导出课表 / 仅导出外观」——导出侧拆成两路，
            // 导入侧仍是一路（三种 schema 全认，用户不用先判断文件类型）。
            _actionTile(
              icon: Icons.table_chart_rounded,
              title: S.tr('导出课表'),
              onTap: _exportTablesOnly,
            ),
            _actionTile(
              icon: Icons.palette_outlined,
              title: S.tr('仅导出外观'),
              onTap: _exportAppearanceOnly,
            ),
            _actionTile(
              icon: Icons.download_rounded,
              title: S.tr('导入方案'),
              onTap: _importBundle,
            ),
          ],
        ),
      ];

  /// 恢复默认设置（v1.6.2）：外观/显示类设置全部回到出厂默认
  /// （网格线、线宽深浅、非本周课程颜色、背景图、圆角、内边距、边框…）。
  /// 课程内容与「已忽略的冲突课程」不受影响。
  Future<void> _resetDisplaySettings({Set<String>? keys}) async {
    final ok = await _confirmAppearance(
      keys == null ? '恢复默认设置' : '恢复本组默认设置',
      S.tr(keys == null ? '恢复当前范围的课表外观。' : '只恢复这一组的外观设置。'),
      '恢复默认',
    );
    if (!ok || !mounted) return;
    await _updateDisplay({
      for (final entry in CourseStorage.defaultAppearance().entries)
        if (keys == null || keys.contains(entry.key)) entry.key: entry.value,
      if (keys == null) 'schemeUserPicked': true,
    }, confirmed: _beforePreview == null);
    if (mounted && _beforePreview == null) _toast(S.tr('已恢复默认设置'));
  }

  Set<String> get _appearanceGroupKeys => switch (_tab) {
        _Section.layout => {..._gridKeys, ..._dateKeys},
        _Section.colors => {..._backgroundKeys, 'scheme'},
        _ => CourseStorage.appearanceKeys
            .where((key) =>
                key != 'scheme' &&
                !_gridKeys.contains(key) &&
                !_backgroundKeys.contains(key) &&
                !_dateKeys.contains(key))
            .toSet(),
      };

  String _fmtNum(double v) => (v - v.roundToDouble()).abs() < 0.001
      ? v.round().toString()
      : v.toStringAsFixed(1);

  /// 第 4 条：把当前学期的课表传成「班级课表」，别人就能搜到。
  ///
  /// 学期用当前时间推（与在线课表页同一个函数），不看用户正在翻第几周 ——
  /// 上传是「我这学期上什么」，不是「我正在看哪一周」。
  Future<void> _openUploadToClass() async {
    final (xnm, xqm) = CourseStorage.semesterArgsFor(DateTime.now());
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TimetableUploadPage(term: TimetableTerm(xnm, xqm)),
      ),
    );
    if (created == true && mounted) {
      _toast(S.tr('已提交，审核通过后其他同学就能搜到'));
    }
  }

  Future<void> _dismissExportTip() async {
    await StorageService.saveGuideSeen('course_export');
    if (!mounted) return;
    setState(() => _showExportTip = false);
  }

  void _wakeUpGuide() {
    showDialog<void>(
        context: context,
        builder: (dialogContext) => EntryDialog(
              title: S.tr('手动调出 wakeup'),
              action: S.tr('知道了'),
              onSave: () => Navigator.of(dialogContext).pop(),
              children: [
                Text(S.tr('从「日常」开始预览，依次调整以下三项，最后在「方案」里选择应用范围。')),
                const SizedBox(height: 12),
                Text(S.tr('布局'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.actionColor)),
                const SizedBox(height: 4),
                Text(S.tr(
                    '显示非本周课程，淡化 65%。课节高度 72，时间列宽度 32，日期栏高度 44。打开简洁表头和今天排在最后。')),
                const SizedBox(height: 12),
                Text(S.tr('课程卡'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.actionColor)),
                const SizedBox(height: 4),
                Text(
                    S.tr('开启彩色白字卡和周次标签，关闭显示任课老师。圆角 5，内边距 3，块间距 1.5，边框粗细 1.2。')),
                const SizedBox(height: 12),
                Text(S.tr('配色'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.actionColor)),
                const SizedBox(height: 4),
                Text(S.tr(
                    '选 wakeup，再到课表背景色里选「雾蓝」。也可以手动设置双色渐变，从 #E8E8F4 到 #BECEE5，纵向，强度 100%。')),
              ],
            ));
  }

  Widget _buildSchemeChoices() => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.gapMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                  child: Text(S.tr('预置方案'),
                      style: const TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight: FontWeight.w600))),
              Flexible(
                  child: TextButton(
                onPressed: _wakeUpGuide,
                child: FittedBox(
                    fit: BoxFit.scaleDown, child: Text(S.tr('手动调出 wakeup'))),
              )),
            ]),
            CourseSchemeChoices(
              selected: CourseSchemeChoices.matching(_display),
              onSelected: _selectPreviewScheme,
            ),
            if (context.tokens.isAiry) _airyChoices(),
          ],
        ),
      );

  Widget _scopePicker() => userCard(
        context,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.gapSm),
        child: CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(S.tr('仅用于这份课表'),
              style: const TextStyle(fontSize: AppTheme.fontSmall)),
          subtitle: Text(
              _onlyThisTable
                  ? _tableName
                  : S.tr(_hasTableAppearance
                      ? (_draftKeys == null ? '本表改为跟随全局外观' : '同步修改全局和本表')
                      : '设为全局外观'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          dense: true,
          activeColor: _selectionColor,
          checkColor: context.isDark ? context.surfaceColor : Colors.white,
          value: _onlyThisTable,
          onChanged: _applyingPreview
              ? null
              : (value) => setState(() => _onlyThisTable = value == true),
        ),
      );

  Widget _buildApplyBar() {
    return Material(
      color: context.surfaceColor,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 1, color: context.borderColor),
            Row(
              children: [
                Expanded(
                    child: TextButton(
                  onPressed: _applyingPreview ? null : _cancelPreview,
                  style: TextButton.styleFrom(
                    foregroundColor: context.textSecondary,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  child: FittedBox(
                      fit: BoxFit.scaleDown, child: Text(S.tr('取消预览'))),
                )),
                const SizedBox(width: AppTheme.gapSm),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _applyingPreview ? null : _applyPreview,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 10),
                      backgroundColor: context.tokens.isAiry
                          ? context.tokens.ctaFill
                          : _selectionColor,
                      foregroundColor: context.tokens.isAiry
                          ? context.tokens.ctaForeground
                          : (context.isDark
                              ? context.surfaceColor
                              : Colors.white),
                    ),
                    child: Text(
                        S.tr(_applyingPreview
                            ? '正在应用…'
                            : _onlyThisTable
                                ? '应用到本表'
                                : '应用到全局'),
                        textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _weekPreview(double height) {
    if (height < 60) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: userCard(
        context,
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(builder: (_, constraints) {
          // 以正常课表宽度排版后整体缩小，避免窄屏日期和课程名互相挤压。
          final width = constraints.maxWidth;
          final logicalWidth = width.clamp(440.0, double.infinity);
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: logicalWidth,
              child: _previewGrid(_values, height * logicalWidth / width),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildSettingsNav() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.gapMd),
      child: Row(
        children: [
          for (final section in _Section.values)
            if (!widget.appearanceOnly || section != _Section.data)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _tab == section,
                  child: InkWell(
                    onTap: () => setState(() => _tab = section),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 46),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(
                          width: _tab == section ? 2 : 1,
                          color: _tab == section
                              ? _selectionColor
                              : context.borderColor,
                        )),
                      ),
                      child: Text(S.tr(section.title),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            fontWeight: _tab == section
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _tab == section
                                ? _selectionColor
                                : context.textSecondary,
                          )),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _collapsible({
    required String key,
    required IconData icon,
    required String title,
    required List<Widget> children,
    bool advanced = false,
  }) {
    final open = _expanded.contains(key);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, color: context.borderColor));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: userCard(
        context,
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() {
                if (open) {
                  _expanded.remove(key);
                } else {
                  _expanded.add(key);
                }
              }),
              // 头部底色比组内选项稍暗：把「分组标题」与「选项」区分开
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  borderRadius: open
                      ? BorderRadius.vertical(
                          top: Radius.circular(AppTheme.radiusLg))
                      : AppTheme.radiusLgAll,
                  color: context.textPrimary.withValues(alpha: .035),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: _selectionColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(title,
                            style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight: FontWeight.w600,
                              color: context.textPrimary,
                            )),
                      ),
                      // 高级项标一下，避免用户以为「藏起来的是必需设置」。
                      if (advanced) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: context.textTertiary.withValues(alpha: 0.10),
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                          ),
                          child: Text(S.tr('高级'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                        ),
                        const SizedBox(width: 8),
                      ],
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Icon(Icons.keyboard_arrow_down_rounded,
                            size: 20, color: context.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (open) ...[
              Divider(height: 1, color: context.borderColor),
              ...rows,
            ],
          ],
        ),
      ),
    );
  }

  /// 恢复已忽略的冲突课程（v1.6.0）：单个恢复或全部恢复 ——
  /// 移出忽略名单后，下次同步这些课会重新出现。
  Future<void> _showRestoreDialog() async {
    var keys = List<String>.from(_dropped);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
          title: Text(S.tr('已忽略的冲突课程'),
              style: const TextStyle(
                  fontSize: AppTheme.fontTitle, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: (MediaQuery.of(context).size.width - 80)
                .clamp(0.0, 320.0)
                .toDouble(),
            child: keys.isEmpty
                ? Text(S.tr('没有已忽略的课程'),
                    style: const TextStyle(fontSize: AppTheme.fontBody))
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final k in keys)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(_droppedLabel(k),
                                style: const TextStyle(
                                    fontSize: AppTheme.fontSmall)),
                            trailing: TextButton(
                              onPressed: () async {
                                final next = List<String>.from(keys)..remove(k);
                                await StorageService.saveDroppedCourseKeys(
                                    next);
                                // 恢复的课可能又是一处冲突 → 让冲突提醒重新对它生效
                                await StorageService.saveAcknowledgedConflicts(
                                    const <String>[]);
                                setModal(() => keys = next);
                                if (mounted) setState(() => _dropped = next);
                              },
                              child: Text(S.tr('恢复')),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            if (keys.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await StorageService.saveDroppedCourseKeys(const <String>[]);
                  // 同上：恢复后让冲突提醒重新生效
                  await StorageService.saveAcknowledgedConflicts(
                      const <String>[]);
                  setModal(() => keys = <String>[]);
                  if (mounted) setState(() => _dropped = const <String>[]);
                },
                child: Text(S.tr('全部恢复'),
                    style: const TextStyle(color: Colors.grey)),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: Text(S.tr('完成'))),
          ],
        );
      }),
    );
  }

  Widget _schemeChip(CourseColorScheme s, CourseColorScheme cur) {
    final selected = s == cur;
    // 示例色取自调色板里对比明显的四色（蓝 / 粉 / 绿 / 黄）
    const demo = [0xFFD2E5F8, 0xFFF8D2D7, 0xFFD2F0E5, 0xFFF8F3D2];
    return GestureDetector(
      onTap: () => _applyScheme(s),
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: selected ? _selectionColor : context.borderColor,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final c in demo)
                  Container(
                    width: 13,
                    height: 13,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: courseColorFor(c, s, chalk: _values.chalkCards),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              s.label,
              style: TextStyle(
                fontSize: AppTheme.fontCaption,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? _selectionColor : context.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> get _cardOrder =>
      CourseStorage.cardFieldOrder(_display['cardFieldOrder']);

  Widget _choiceRow<T>({
    required IconData icon,
    required String title,
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: _selectionColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        color: context.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(S.tr(option.$2),
                      style: const TextStyle(fontSize: AppTheme.fontSmall)),
                  selected: option.$1 == value,
                  showCheckmark: false,
                  onSelected: (_) => onChanged(option.$1),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _appearanceScopeCard() => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.gapMd),
        child: userCard(
          context,
          padding: EdgeInsets.zero,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.layers_outlined, color: _selectionColor),
            title: Text(S.tr('当前课表外观')),
            subtitle: Text(
              '$_tableName · ${_boundPreset ?? S.tr(_hasTableAppearance ? '独立外观' : '跟随全局外观')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _selectTableAppearance,
          ),
        ),
      );

  Widget _appearancePresetCard() {
    return _collapsible(
      key: 'presets',
      icon: Icons.palette_outlined,
      title: S.tr('我的外观方案'),
      children: [
        _actionTile(
          icon: Icons.bookmark_add_outlined,
          title: S.tr('保存当前外观'),
          onTap: _saveAppearancePreset,
        ),
        // 2026-11-04（m20128 #2）：导出/导入并进「完整方案」——只留这一个
        // 能全量控制各项参数的入口，避免两个位置各带走一半。
        if (_presets.isEmpty)
          AppEmptyState(
            variant: EmptyArtVariant.calendar,
            title: S.tr('还没有保存的方案'),
            compact: true,
          )
        else
          for (final name in _presets.keys)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: Icon(Icons.bookmark_outline_rounded,
                  size: 20, color: context.textTertiary),
              title: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppTheme.fontBody)),
              trailing: PopupMenuButton<String>(
                tooltip: S.tr('管理方案'),
                onSelected: (action) {
                  switch (action) {
                    case 'rename':
                      unawaited(_saveAppearancePreset(rename: name));
                    case 'copy':
                      unawaited(_saveAppearancePreset(copyOf: name));
                    case 'delete':
                      unawaited(_deleteAppearancePreset(name));
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rename', child: Text(S.tr('重命名'))),
                  PopupMenuItem(value: 'copy', child: Text(S.tr('另存为'))),
                  PopupMenuItem(value: 'delete', child: Text(S.tr('删除'))),
                ],
              ),
              onTap: () => _applyAppearancePreset(name),
            ),
      ],
    );
  }

  /// 课表背景色（与背景图**二选一**）。
  Widget _colorTile() {
    final argb = _bgColor;
    final end = _values.gradientEnd;
    final gradient = _values.bgGradient;
    final imgOn = _bgPath.isNotEmpty;
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _colorOpen = !_colorOpen),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Row(
                children: [
                  Icon(Icons.palette_rounded, size: 20, color: _selectionColor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.tr('课表背景色'),
                            style: TextStyle(
                                fontSize: AppTheme.fontBody,
                                color: context.textPrimary)),
                        if (imgOn)
                          Text(S.tr('已设背景图，选色会清掉图片'),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textTertiary)),
                      ],
                    ),
                  ),
                  if (argb != null)
                    ClipRRect(
                      borderRadius: AppTheme.radiusSmAll,
                      child: SizedBox(
                          width: 52,
                          height: 30,
                          child: CourseColorCanvas(
                            color: Color(argb),
                            endColor: end == null ? null : Color(end),
                            strength: gradient ? _values.bgGradientStrength : 0,
                            style: _values.bgGradientStyle,
                          )),
                    ),
                  const SizedBox(width: 6),
                  Icon(_colorOpen ? Icons.expand_less : Icons.expand_more,
                      size: 20, color: context.textTertiary),
                ],
              ),
            ),
          ),
        ),
        if (_colorOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CourseBgColorPicker(
                  initial: argb,
                  end: end,
                  gradient: gradient,
                  gradientStyle: _values.bgGradientStyle,
                  onPair: (start, last, enabled, reset) => _updateDisplay({
                    'backgroundColor': start,
                    'gradientEnd': last,
                    'backgroundImage': '',
                    'bgGradient': enabled,
                    if (reset) 'bgGradientStrength': 1.0,
                    if (reset) 'bgGradientStyle': 'vertical',
                  }),
                  onEndChanged: (value) => _liveBackground({
                    ..._display,
                    'backgroundColor': argb ?? CourseStorage.mistTop,
                    'gradientEnd': value,
                    'backgroundImage': ''
                  }),
                  gradientStrength:
                      (_display['bgGradientStrength'] as num?)?.toDouble() ??
                          0.78,
                  onGradientStrengthChanged: (v) =>
                      _liveSlider('bgGradientStrength', v),
                  onGradientStrengthCommitted: _commitSliders,
                  onChanged: (v) => _liveBackground({
                    ..._display,
                    'backgroundColor': v,
                    'backgroundImage': ''
                  }),
                  onColorCommitted: _commitBackgroundColor,
                ),
                if (_display['bgGradient'] != false)
                  _choiceRow<String>(
                    icon: Icons.gradient_rounded,
                    title: S.tr('渐变样式'),
                    value:
                        _display['bgGradientStyle']?.toString() ?? 'vertical',
                    options: const [
                      ('vertical', '纵向'),
                      ('diagonal', '斜向'),
                      ('glow', '柔光'),
                    ],
                    onChanged: (value) => _set('bgGradientStyle', value),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: argb == null
                        ? null
                        : () => _updateDisplay({
                              'backgroundColor': null,
                              'gradientEnd': null,
                              'bgGradient': true,
                              'bgGradientStrength': .78,
                              'bgGradientStyle': 'vertical',
                            }),
                    child: Text(S.tr('恢复默认'),
                        style: const TextStyle(fontSize: AppTheme.fontSmall)),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _imageIntensityTile() => _sliderTile(
        icon: Icons.opacity_rounded,
        title: S.tr('背景图可见度'),
        value: 1 - _values.backgroundDim,
        min: 0.05,
        max: 1,
        divisions: 19,
        format: (value) => '${(value * 100).round()}%',
        onChanged: (value) =>
            _liveSlider('backgroundDim', (1 - value).clamp(0.0, 0.95)),
        onChangeEnd: _commitSliders,
      );

  Widget _imageTile() => SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: [
              Icon(Icons.wallpaper_rounded, size: 20, color: _selectionColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(S.tr('课表背景图'),
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        color: context.textPrimary)),
              ),
              if (_hasBg)
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  child: Image.file(
                    File(_bgPath),
                    width: 32,
                    height: 32,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              if (_hasBg)
                IconButton(
                  tooltip: S.tr('清除背景图'),
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: Color(0xFF9CA3AF)),
                  onPressed: _clearBackground,
                ),
              IconButton(
                tooltip: S.tr('选择图片'),
                icon: const Icon(Icons.add_photo_alternate_outlined,
                    size: 20, color: Color(0xFF9CA3AF)),
                onPressed: _pickBackground,
              ),
            ],
          ),
        ),
      );
}

/// 右上角导出菜单的三个选项。
///
/// 与 [_BundleImportKind] 一一对应：导出分三种，导入也分三种，
/// 用户看到的名字一致（课程方案 / 个性化外观方案 / 整体方案）。
enum _ExportKind { tables, appearance, all }
