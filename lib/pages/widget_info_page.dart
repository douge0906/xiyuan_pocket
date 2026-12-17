import '../widgets/widget_opacity.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/countdown_store.dart';
import '../services/exam_storage.dart';
import '../services/storage_service.dart';
import '../services/widget_sync_service.dart';
import '../services/widget_prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/style_chrome.dart';
import '../widgets/widget_appearance_editor.dart';
import 'countdown_page.dart';

import '../widgets/state_views.dart';
import '../services/app_locale.dart';

enum WidgetInfoKind { exam, card, countdown }

/// 考试倒计时 / 校园卡余额小组件的数据与刷新页。
///
/// 真正的小组件由 Android 原生 Provider 渲染；这里负责展示当前数据并手动同步。
class WidgetInfoPage extends StatefulWidget {
  const WidgetInfoPage({super.key, required this.kind});

  final WidgetInfoKind kind;

  @override
  State<WidgetInfoPage> createState() => _WidgetInfoPageState();
}

class _WidgetInfoPageState extends State<WidgetInfoPage> {
  bool _loading = true;
  String _headline = '';
  String _detail = '';
  String _theme = 'system';
  double _scale = 1;
  int? _opacity;
  Color _accent = AppTheme.primaryColor;
  int _generation = 0;

  bool get _isExam => widget.kind == WidgetInfoKind.exam;
  bool get _isCountdown => widget.kind == WidgetInfoKind.countdown;

  String get _widgetKindName => _isExam
      ? 'exam'
      : _isCountdown
          ? 'countdown'
          : 'card';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_generation;
    final theme = await WidgetPrefs.themeFor(_widgetKindName);
    final accent = await WidgetPrefs.accentFor(_widgetKindName);
    final scale = await WidgetPrefs.fontScaleFor(_widgetKindName);
    String headline = '';
    String detail = '';
    if (_isExam) {
      final exam = await ExamStorage.nextExam();
      headline = exam?.name ?? '暂无考试安排';
      detail = exam == null
          ? '打开考试安排查询并同步后再来看'
          : '${exam.date.year}-${exam.date.month.toString().padLeft(2, '0')}-'
              '${exam.date.day.toString().padLeft(2, '0')} · '
              '${exam.daysLeft <= 0 ? '今天' : '还有 ${exam.daysLeft} 天'}'
              '${exam.classroom.isEmpty ? '' : ' · ${exam.classroom}'}';
    } else if (_isCountdown) {
      // 2026-11-05（用户 m24837）：倒数日组件的数据页。
      // 显示的是「组件当前会渲染什么」——默认取今天及以后最近的 3 条。
      await CountdownStore.instance.ensureLoaded();
      final now = DateTime.now();
      final shown = CountdownStore.instance.forWidget(now);
      final total = CountdownStore.instance.items.length;
      headline = shown.isEmpty ? '还没有倒数日' : '${shown.length} 条倒数日';
      detail = shown.isEmpty
          ? '去倒数日页添加，或点下方「添加」'
          : [
              for (final e in shown) '${e.title} · ${e.label(now)}',
            ].join('\n');
      if (total > shown.length) {
        detail = '$detail\n（库里共 $total 条）';
      }
    } else {
      final cache = await StorageService.loadCardBalanceCache();
      headline =
          cache == null ? '¥ --' : '¥ ${cache.balance.toStringAsFixed(2)}';
      detail = cache == null
          ? '登录后会自动刷新余额'
          : '更新于 ${cache.savedAt.month}-${cache.savedAt.day} '
              '${cache.savedAt.hour.toString().padLeft(2, '0')}:'
              '${cache.savedAt.minute.toString().padLeft(2, '0')}';
    }
    if (!mounted || request != _generation) return;
    setState(() {
      _theme = theme;
      _scale = scale;
      final rgb = int.tryParse(accent.replaceFirst('#', ''), radix: 16);
      _accent = rgb == null ? AppTheme.primaryColor : Color(0xff000000 | rgb);
      _headline = headline;
      _detail = detail;
      _loading = false;
     });
     if (_opacity == null) {
       final value = await WidgetOpacity.read(_widgetKindName);
       if (mounted && request == _generation && _opacity == null) {
         setState(() => _opacity = value);
       }
     }
  }

  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    var cached = false;
    try {
      if (_isExam) {
        await WidgetSyncService.syncExamWidget();
      } else if (_isCountdown) {
        await WidgetSyncService.syncCountdownWidget();
      } else {
        try {
          await ApiService.fetchCardBalance();
        } catch (_) {
          cached = true;
        }
        await WidgetSyncService.syncCardWidget();
      }
      final counts = await WidgetSyncService.renderNow();
      await _load();
      if (!mounted) return;
      final count = counts[_widgetKindName] ?? 0;
      final message = cached
          ? S.tr('余额查询失败，保留上次数据')
          : counts.isEmpty
              ? S.tr('已请求刷新，请在桌面查看')
              : count == 0
                  ? S.tr('尚未添加此组件')
                  : S.tr('小组件数据已刷新');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 2026-11-05（用户 m24837）：三种信息组件统一走这个页，
    // 倒数日组件也在这里设置外观（用户要求：个性化设置在对应小组件页面）。
    final title = _isExam
        ? '考试倒计时组件'
        : _isCountdown
            ? '倒数日组件'
            : '校园卡余额组件';
    final dark = _theme == 'dark' ||
        (_theme == 'system' && Theme.of(context).brightness == Brightness.dark);
    final foreground = dark ? Colors.white : const Color(0xFF1F2937);
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr(title),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: S.tr('立即刷新小组件数据'),
            onPressed: _refreshing ? null : _refresh,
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
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Container(
                  alignment: Alignment.center,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: .09),
                    borderRadius: AppTheme.radiusLgAll,
                  ),
                  child: Container(
                    constraints: BoxConstraints(
                        maxWidth: _isCountdown ? 310 : 240,
                        minHeight: _isExam ? 150 : 90),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: (dark ? const Color(0xff1e1e1e) : Colors.white).withValues(alpha: (_opacity ?? 100) / 100),
                      borderRadius: AppTheme.radiusLgAll,
                      border:
                          Border.all(color: foreground.withValues(alpha: .1)),
                    ),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Icon(
                                _isExam
                                    ? Icons.event_note_rounded
                                    : _isCountdown
                                        ? Icons.hourglass_bottom_rounded
                                        : Icons.credit_card_rounded,
                                size: 18,
                                color: dark && _accent.computeLuminance() < .18
                                    ? foreground
                                    : _accent),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(
                                    S.tr(_isExam
                                        ? '考试倒计时'
                                        : _isCountdown
                                            ? '倒数日'
                                            : '校园卡余额'),
                                    style: TextStyle(
                                        fontSize: AppTheme.fontSmall * _scale,
                                        color: foreground.withValues(
                                            alpha: .75)))),
                          ]),
                          const SizedBox(height: 12),
                          Text(_headline,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: AppTheme.fontTitle * _scale,
                                  color: foreground)),
                          const SizedBox(height: 4),
                          Text(_detail,
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall * _scale,
                                  color: foreground.withValues(alpha: .7))),
                        ]),
                  ),
                ),
                if (_isCountdown)
                  TextButton.icon(
                    icon: const Icon(Icons.edit_calendar_outlined),
                    onPressed: () async {
                      await Navigator.of(context).push<void>(MaterialPageRoute(
                          builder: (_) => const CountdownPage()));
                      if (mounted) await _load();
                    },
                    label: Text(S.tr('添加 / 管理倒数日')),
                  ),
                const SizedBox(height: 12),
                WidgetAppearanceEditor(
                  kind: _widgetKindName,
                  onOpacityPreview: (v) => setState(() => _opacity = v),
                  title: '组件外观',
                  onSync: () async {
                    await _load();
                    if (_isExam) {
                      await WidgetSyncService.syncExamWidget();
                    } else if (_isCountdown) {
                      await WidgetSyncService.syncCountdownWidget();
                    } else {
                      await WidgetSyncService.syncCardWidget();
                    }
                  },
                ),
              ],
            ),
    );
  }
}
