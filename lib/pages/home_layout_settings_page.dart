import '../widgets/app_card.dart';
import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/home_prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/coach_tip.dart';

/// 首页个性化设置（2026-10-16 新功能）。
///
/// 用户要求：把首页拆成 **信息栏 / 周次选择栏 / 今日待办小卡片 / 天气卡片 / 待办事项** 五块，
/// 每块都能单独隐藏；入口放在首页**右上角**，页面 UI 仿其余设置页。
///
/// 改动**即时生效** —— 直接写进 [HomePrefs]，首页监听它的 notifier 重建，
/// 返回首页就已经是新样子，不需要重启（与「底部导航」设置页同一套路）。
class HomeLayoutSettingsPage extends StatelessWidget {
  const HomeLayoutSettingsPage({super.key});

  /// (板块 id, 图标, 名称) —— 顺序与首页从上到下的顺序一致。
  static const List<(String, IconData, String)> _blocks =
      <(String, IconData, String)>[
    (HomePrefs.idHeader, Icons.dashboard_rounded, '信息栏'),
    (HomePrefs.idWeekStrip, Icons.calendar_view_week_rounded, '周次选择栏'),
    (HomePrefs.idOverview, Icons.insights_rounded, '今日待办小卡片'),
    (HomePrefs.idWeather, Icons.wb_sunny_rounded, '天气卡片'),
    (HomePrefs.idTodos, Icons.checklist_rounded, '待办事项'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: Text(S.tr('首页个性化'),
            style: TextStyle(
                fontSize: AppTheme.fontHeading, fontWeight: FontWeight.w600)),
      ),
      body: StyleAtmosphereBackdrop(
          child: Stack(children: [
        ValueListenableBuilder<int>(
          valueListenable: HomePrefs.notifier,
          builder: (context, _, __) => ReorderableListView.builder(
            buildDefaultDragHandles: false,
            onReorder: HomePrefs.reorder,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            itemCount: HomePrefs.order.length,
            itemBuilder: (context, index) {
              final id = HomePrefs.order[index];
              final row = _row(
                  context, _blocks.firstWhere((item) => item.$1 == id), index);
              return Padding(
                key: ValueKey(id),
                padding: const EdgeInsets.only(bottom: 8),
                child: context.designStyle.isClassic
                    ? Material(
                        color: context.cardColor,
                        shape: RoundedRectangleBorder(
                          side: BorderSide(color: context.borderColor),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusLg),
                        ),
                        child: row,
                      )
                    : AppCard(
                        radius: AppTheme.radiusLg,
                        patchIndex: index,
                        child: row),
              );
            },
          ),
        ),
        const FirstUseTip(
          id: 'home_reorder',
          topOffset: 82,
          title: '首页由你排列',
          message: '按住右侧手柄上下拖动卡片。关闭开关只会隐藏卡片，不会改变排序。',
        ),
      ])),
    );
  }

  /// 一行：图标 + 名称 + 显示开关（仿「底部导航」设置页的行样式）。
  Widget _row(BuildContext context, (String, IconData, String) b, int index) {
    final id = b.$1;
    final on = HomePrefs.isShown(id);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            Icon(b.$2,
                size: 20,
                color: on ? context.actionColor : context.textTertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                S.tr(b.$3),
                style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  color: on ? context.textPrimary : context.textTertiary,
                ),
              ),
            ),
            Transform.scale(
              scale: 0.8,
              child: Switch(
                value: on,
                onChanged: (v) => HomePrefs.setShown(id, v),
              ),
            ),
            ReorderableDragStartListener(
              index: index,
              child: SizedBox(
                width: 46,
                height: 54,
                child: Icon(Icons.drag_handle_rounded,
                    color: context.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
