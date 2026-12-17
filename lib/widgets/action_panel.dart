import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_card.dart';

/// 所有快捷操作使用同一张主题卡片，关闭按钮不跟随内容滚动。
class ActionPanel extends StatelessWidget {
  const ActionPanel(
      {super.key, required this.title, this.caption, required this.child});
  final String title;
  final String? caption;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: AppCard(
                bordered: true,
                radius: t.style.isClassic ? 20 : t.radiusLg,
                padding: EdgeInsets.zero,
                child: Material(
                    type: MaterialType.transparency,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Padding(
                          padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                    child: Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(title,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          context.textPrimary,
                                                      height: 1.28)),
                                              if (caption != null)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            top: 4),
                                                    child: Text(caption!,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: context
                                                                .textSecondary)))
                                            ]))),
                                const CloseButton()
                              ])),
                      Divider(height: 1, color: context.borderColor),
                      Flexible(
                          child: SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(14, 10, 14, 16),
                              child: child))
                    ])))));
  }
}

typedef PanelItem = ({String id, String label, IconData icon});
PanelItem panelItem(String label, IconData icon, {String? id}) =>
    (id: id ?? label, label: label, icon: icon);

Future<String?> pickAction(
        BuildContext context, String title, List<PanelItem> items,
        {String? selected, String? caption, int? groupAt}) =>
    showDialog<String>(
        context: context,
        builder: (ctx) => ActionPanel(
            title: title,
            caption: caption,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, item) in items.indexed) ...[
                if (i == groupAt) Divider(color: ctx.borderColor, height: 16),
                _PanelTile(item, chosen: item.id == selected),
              ]
            ])));

class _PanelTile extends StatelessWidget {
  const _PanelTile(this.item, {this.chosen = false, this.grid = false});
  final PanelItem item;
  final bool chosen, grid;
  @override
  Widget build(BuildContext context) {
    final ink = ['删除', '仅本次停课'].contains(item.label)
        ? context.dangerColor
        : context.actionColor;
    final radius = BorderRadius.circular(context.tokens.radiusMd);
    return Material(
        color: chosen
            ? ink.withValues(alpha: .12)
            : grid
                ? context.subtleFill
                : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
            borderRadius: radius,
            onTap: () => Navigator.pop(context, item.id),
            child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: grid ? 4 : 10, vertical: grid ? 12 : 9),
                child: grid
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(item.icon, size: 23, color: ink),
                        const SizedBox(height: 7),
                        Text(item.label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: context.textPrimary))
                      ])
                    : Row(children: [
                        Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                                color: ink.withValues(alpha: .09),
                                borderRadius: BorderRadius.circular(
                                    context.tokens.radiusSm)),
                            child: Icon(item.icon, size: 19, color: ink)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(item.label,
                                style: TextStyle(
                                    fontSize: 15,
                                    color: context.textPrimary,
                                    fontWeight: chosen
                                        ? FontWeight.w700
                                        : FontWeight.w500))),
                        if (chosen)
                          Icon(Icons.check_circle_rounded,
                              size: 20, color: ink),
                      ]))));
  }
}

class ActionGrid extends StatelessWidget {
  const ActionGrid(this.items, {super.key});
  final List<PanelItem> items;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (ctx, c) {
        final min = MediaQuery.textScalerOf(ctx).scale(13) * 5 + 12;
        final count = ((c.maxWidth + 8) / (min + 8)).floor().clamp(1, 3);
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final item in items)
            SizedBox(
                width: (c.maxWidth + 8) / count - 8.1,
                child: _PanelTile(item, grid: true))
        ]);
      });
}
