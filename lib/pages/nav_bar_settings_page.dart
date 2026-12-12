import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';
import 'user/user_cards.dart';

/// 底部导航自定义（v1.7.0）。
///
/// 用户要求：**除用户页以外，底部导航的页面都可以隐藏，也可以随意调节顺序**。
///  · 拖动右侧的手柄可以上下排序；
///  · 右侧开关控制「是否显示」；
///  · 用户页**固定显示**：没有拖动手柄、开关锁死（用锁图标占位，不堆说明文字）。
///
/// 改动**即时生效**（写进 [NavPrefs.notifier]，MainApp 监听它重建导航条），
/// 返回时底部导航已经是新样子，不需要重启。
///
/// 2026-12-08：顶部加了「预设 + 实时预览」。以前「极简模式」只是隐藏项
/// 的组合，关掉时会被硬写回默认四页，用户自己的排序就丢了；现在预设是
/// 显式状态，极简会先备份、退出时恢复。
class NavBarSettingsPage extends StatefulWidget {
  const NavBarSettingsPage({super.key});

  @override
  State<NavBarSettingsPage> createState() => _NavBarSettingsPageState();
}

class _NavBarSettingsPageState extends State<NavBarSettingsPage> {
  void _onReorder(int oldIndex, int newIndex) {
    final order = List<NavPage>.from(NavPrefs.layout.order);
    if (oldIndex < 0 || oldIndex >= order.length) return;
    // ReorderableListView 的 newIndex 是「插入前的下标」，下移时要减一
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= order.length) return;
    final moved = order.removeAt(oldIndex);
    order.insert(newIndex, moved);
    NavPrefs.setOrder(order);
  }

  Future<void> _applyPreset(NavPreset p) async {
    await NavPrefs.applyPreset(p);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: Text(S.tr('底部导航'),
            style: TextStyle(
                fontSize: AppTheme.fontHeading, fontWeight: FontWeight.w600)),
      ),
      body: StyleAtmosphereBackdrop(
          child: ValueListenableBuilder<NavLayout>(
        valueListenable: NavPrefs.notifier,
        builder: (context, layout, __) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            userCard(
              context,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.tr('预设'),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textTertiary)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final p in NavPreset.values)
                        ChoiceChip(
                          label: Text(p.label,
                              style: const TextStyle(
                                  fontSize: AppTheme.fontSmall)),
                          selected: NavPrefs.preset == p,
                          onSelected: (_) => _applyPreset(p),
                          showCheckmark: false,
                          selectedColor: p == NavPreset.minimal
                              ? Colors.black
                              : context.actionColor.withValues(alpha: 0.14),
                          side: BorderSide(
                            color: NavPrefs.preset == p
                                ? context.actionColor
                                : context.borderColor,
                          ),
                          backgroundColor: context.surfaceColor,
                          labelStyle: TextStyle(
                            color: NavPrefs.preset == p
                                ? (p == NavPreset.minimal
                                    ? Colors.white
                                    : context.actionColor)
                                : context.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // 实时预览：和底部导航用同一份顺序与显隐，改完立刻能看见。
                  _NavPreview(layout: layout),
                ],
              ),
            ),
            const SizedBox(height: 12),
            userCard(
              context,
              padding: EdgeInsets.zero,
              child: ReorderableListView(
                // 外层已经是 ListView → 内层不再自己滚
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                // 整行拖动会和开关抢手势 → 只认右侧那个手柄
                buildDefaultDragHandles: false,
                onReorder: _onReorder,
                children: [
                  for (int i = 0; i < layout.order.length; i++)
                    _row(context, layout.order[i], i, layout: layout),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // 固定页单独一张卡：一眼看出它不在上面那张"可调"的卡里
            userCard(
              context,
              padding: EdgeInsets.zero,
              child: _pinnedRow(context),
            ),
          ],
        ),
      )),
    );
  }

  /// 可调项：图标 + 名称 + 显示开关 + 拖动手柄。
  Widget _row(BuildContext context, NavPage page, int index,
      {required NavLayout layout}) {
    final on = !layout.hidden.contains(page);
    return SizedBox(
      // ⚠️ ReorderableListView 的每个 child 必须有稳定 key
      key: ValueKey<String>(page.id),
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            Icon(page.icon,
                size: 20,
                color: on ? context.actionColor : context.textTertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                page.label,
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
                onChanged: (v) => NavPrefs.setHidden(page, !v),
              ),
            ),
            // 热区 48：40 宽的手柄在真机上很难拖中。
            SizedBox(
              width: 48,
              child: Center(
                child: ReorderableDragStartListener(
                  index: index,
                  child: Icon(Icons.drag_handle_rounded,
                      size: 20, color: context.textTertiary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 固定项（用户页）：没有拖动手柄、开关锁死 —— 只用图标表达，不写说明文字。
  Widget _pinnedRow(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            Icon(kPinnedNavPage.icon, size: 20, color: context.actionColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(kPinnedNavPage.label,
                  style: TextStyle(
                      fontSize: AppTheme.fontBody, color: context.textPrimary)),
            ),
            Transform.scale(
              scale: 0.8,
              child: Switch(
                value: true,
                // 不可关：用户页是账号设置的唯一入口，藏掉就没地方找回来
                onChanged: null,
              ),
            ),
            SizedBox(
              width: 48,
              child: Center(
                child: Icon(Icons.lock_outline_rounded,
                    size: 18, color: context.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部导航的小预览：图标 + 短标签，顺序和显隐与真实导航一致。
class _NavPreview extends StatelessWidget {
  const _NavPreview({required this.layout});

  final NavLayout layout;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: context.scaffoldColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final p in layout.visible)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(p.activeIcon, size: 20, color: context.actionColor),
                const SizedBox(height: 2),
                Text(
                  p.label,
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textSecondary),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
