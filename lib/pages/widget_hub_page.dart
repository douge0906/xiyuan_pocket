import 'package:home_widget/home_widget.dart';
import '../widgets/settings_rows.dart';
import 'weather_settings_page.dart';
import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';

import '../services/widget_sync_service.dart';
import '../theme/app_theme.dart';
import 'widget_info_page.dart';
import 'widget_settings_page.dart';
import '../services/app_locale.dart';

/// 桌面小组件总入口：怎么添加 + 当前组件列表。
class WidgetHubPage extends StatefulWidget {
  const WidgetHubPage({super.key});

  @override
  State<WidgetHubPage> createState() => _WidgetHubPageState();
}

class _WidgetHubPageState extends State<WidgetHubPage>
    with WidgetsBindingObserver {
  bool _checked = false;
  static const _targets = {
    'default': '各自详情',
    'course': '课表',
    'exam': '考试',
    'weather': '天气',
    'card': '一卡通',
  };
  String _target = 'default';
  Future<void> _pickTarget() async {
    final next = await chooseSetting<String>(context,
        title: '点击组件时打开',
        current: _target,
        options: [for (final e in _targets.entries) (e.key, e.value)]);
    if (next == null || next == _target || !mounted) return;
    try {
      if (await HomeWidget.saveWidgetData<String>('pocket_target', next) !=
          true) {
        throw StateError('无法保存点击设置');
      }
      if (mounted) setState(() => _target = next);
      await WidgetSyncService.renderNow();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能更新桌面组件，请重试')));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Set<WidgetComponent> _installed = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  Future<void> _refresh() async {
    final kinds = await WidgetSyncService.installedComponents();
    final target = await HomeWidget.getWidgetData<String>('pocket_target')
        .catchError((_) => null);
    if (mounted) {
      setState(() {
        _installed = kinds;
        _target = target ?? "default";
        _checked = true;
      });
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) await _refresh();
  }

  Future<void> _guide() => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => Dialog(
          backgroundColor: context.cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: AppTheme.radiusLgAll,
            side: BorderSide(color: context.borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                    child: Text(S.tr('如何添加'),
                        style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: AppTheme.fontTitle))),
                IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: S.tr('关闭'),
                    icon: const Icon(Icons.close)),
              ]),
              Flexible(
                  child: SingleChildScrollView(
                      child: Column(children: [
                for (final entry in const [
                  '长按手机桌面空白处',
                  '点「小组件」，找到「掌上锡院」',
                  '选择组件和尺寸，拖到桌面',
                ].indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                              width: 28,
                              child: Text('${entry.$1 + 1}',
                                  style: TextStyle(
                                      color: context.actionColor,
                                      fontWeight: FontWeight.w600))),
                          Expanded(child: Text(S.tr(entry.$2))),
                        ]),
                  ),
              ]))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        title: Text(S.tr('桌面与小组件'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        actions: [TextButton(onPressed: _guide, child: Text(S.tr('如何添加')))],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Text(
                _checked
                    ? S.trArgs('已添加 {n} 种组件', {'n': _installed.length})
                    : S.tr('组件'),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textSecondary)),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, box) {
              final narrow = box.maxWidth < 290 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              final columns = narrow
                  ? 1
                  : box.maxWidth >= 660
                      ? 3
                      : 2;
              final cards = [
                (
                  WidgetComponent.schedule,
                  '下一节课',
                  '2×1',
                  Icons.schedule_rounded,
                  const WidgetSettingsPage()
                ),
                (
                  WidgetComponent.schedule,
                  '今日课表',
                  '2×2',
                  Icons.view_agenda_outlined,
                  const WidgetSettingsPage(initialSize: 'medium')
                ),
                (
                  WidgetComponent.schedule,
                  '今日课表',
                  '4×2',
                  Icons.calendar_month_rounded,
                  const WidgetSettingsPage(initialSize: 'large')
                ),
                (
                  WidgetComponent.exam,
                  '考试倒计时',
                  '2×2',
                  Icons.event_note_rounded,
                  const WidgetInfoPage(kind: WidgetInfoKind.exam)
                ),
                (
                  WidgetComponent.card,
                  '校园卡余额',
                  '2×1',
                  Icons.credit_card_rounded,
                  const WidgetInfoPage(kind: WidgetInfoKind.card)
                ),
                (
                  WidgetComponent.countdown,
                  '倒数日',
                  '2×2',
                  Icons.hourglass_bottom_rounded,
                  const WidgetInfoPage(kind: WidgetInfoKind.countdown)
                ),
                (
                  WidgetComponent.weather,
                  '校园天气',
                  '4×2',
                  Icons.wb_sunny_outlined,
                  const WeatherSettingsPage()
                ),
              ];
              return Column(spacing: 12, children: [
                for (var i = 0; i < cards.length; i += columns)
                  SettingsPreviewRow(columns: columns, children: [
                    for (final (kind, title, size, icon, page)
                        in cards.skip(i).take(columns))
                      Material(
                        color: context.cardColor,
                        shape: RoundedRectangleBorder(
                            borderRadius: AppTheme.radiusLgAll,
                            side: BorderSide(color: context.borderColor)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _open(page),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _silhouette(kind, icon, size),
                                  const SizedBox(height: 12),
                                  Row(children: [
                                    Expanded(
                                        child: Text(S.tr(title),
                                            style: const TextStyle(
                                                fontSize: AppTheme.fontBody,
                                                fontWeight: FontWeight.w600))),
                                    const Icon(Icons.chevron_right_rounded,
                                        size: 18),
                                  ]),
                                  const SizedBox(height: 4),
                                  const Spacer(),
                                  Row(children: [
                                    Text(size,
                                        style: TextStyle(
                                            fontSize: AppTheme.fontSmall,
                                            color: context.textSecondary)),
                                    const Spacer(),
                                    if (_installed.contains(kind))
                                      Tooltip(
                                          message: S.tr('已添加'),
                                          child: Icon(
                                              Icons.check_circle_rounded,
                                              size: 16,
                                              color: context.actionColor)),
                                  ]),
                                ]),
                          ),
                        ),
                      ),
                  ]),
              ]);
            }),
            const SizedBox(height: 16),
            SettingsCard(children: [
              SettingsEntryRow(
                  icon: Icons.touch_app_outlined,
                  title: '点击组件时打开',
                  value: _targets[_target] ?? '各自详情',
                  onTap: _pickTarget),
            ]),
            const Padding(
                padding: EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Text('天气组件始终打开天气详情。')),
          ],
        ),
      ),
    );
  }

  Widget _silhouette(WidgetComponent kind, IconData icon, String size) {
    final accent = switch (kind) {
      WidgetComponent.exam => AppTheme.warning,
      WidgetComponent.card => context.textSecondary,
      WidgetComponent.countdown => context.dangerColor,
      _ => context.actionColor,
    };
    final lines = size == '4×2'
        ? 4
        : size == '2×1'
            ? 1
            : 2;
    return ExcludeSemantics(
        child: Container(
      height: 100,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: accent.withValues(alpha: .075),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd)),
      child: Container(
        width: size == '2×2' ? 90 : 118,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: accent.withValues(alpha: .2))),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: accent, size: 18),
              for (var index = 0; index < lines; index++)
                FractionallySizedBox(
                    widthFactor: index.isEven ? 0.94 : 0.64,
                    child: Container(
                        height: 4,
                        margin: const EdgeInsets.only(top: 7),
                        decoration: BoxDecoration(
                            color: accent.withValues(
                                alpha: index == 0 ? 0.6 : 0.22),
                            borderRadius: BorderRadius.circular(4)))),
            ]),
      ),
    ));
  }
}
