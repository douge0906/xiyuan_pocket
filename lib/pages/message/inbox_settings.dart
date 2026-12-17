import '../../widgets/entry_dialog.dart';
import '../../widgets/settings_rows.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import 'package:flutter/material.dart';
import '../../services/inbox_prefs.dart';
import '../../services/message_channel_service.dart';
import '../brief_settings_page.dart';

class InboxSettings extends StatefulWidget {
  const InboxSettings({super.key});
  @override
  State<InboxSettings> createState() => _Inbox();
}

class _Inbox extends State<InboxSettings> {
  InboxPrefs? p;
  Set<String> subscribed = {};
  Future<void> load() async {
    final next = await InboxPrefs.load();
    final ids = await MessageChannelService.loadSubscribed();
    if (mounted && next.current) {
      setState(() {
        p = next;
        subscribed = ids;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> save(String k, Object v) async {
    await p!.put(k, v);
    if (mounted) setState(() {});
  }

  Future<void> edit(String k, String label) async {
    var text = p!.list(k).join('，');
    final v = await showDialog<String>(
        context: context,
        builder: (ctx) => EntryDialog(
                title: label,
                action: '保存',
                onSave: () => Navigator.pop(ctx, text),
                children: [
                  TextFormField(
                      initialValue: text,
                      decoration: EntryDialog.field(ctx, '多个词用逗号或换行隔开'),
                      onChanged: (v) => text = v,
                      maxLines: 3)
                ]));
    if (v != null && mounted) {
      await save(
          k,
          v
              .split(RegExp(r'[,，、\n]'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = p;
    final channels = MessageChannelService.allChannels
        .where((e) => subscribed.contains(e.id))
        .toList();
    final map = {for (final c in channels) c.id: c.name};
    final order = MessageChannelService.orderedIds(
        map.keys, options?.list('order') ?? []);
    void move(int from, int to) {
      final next = List<String>.of(order);
      next.insert(to, next.removeAt(from));
      save('order', next);
    }

    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text('阅读与栏目')),
        body: SafeArea(
            child: options == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(12), children: [
                    const SettingsSectionLabel('标题关键词'),
                    SettingsCard(
                        children: settingsWithDividers(context, [
                      for (final (k, name) in [
                        ('follow', '关注关键词'),
                        ('block', '屏蔽关键词')
                      ])
                        ListTile(
                            leading: Icon(
                                k == 'follow'
                                    ? Icons.bookmark_outline_rounded
                                    : Icons.visibility_off_outlined,
                                color: context.actionColor),
                            title: Text(name),
                            subtitle: Text(options.list(k).isEmpty
                                ? (k == 'follow' ? '匹配的消息会优先显示' : '隐藏匹配的消息')
                                : options.list(k).join('、')),
                            trailing: const Icon(Icons.edit_outlined),
                            onTap: () => edit(k, name)),
                    ])),
                    const SettingsSectionLabel('阅读偏好'),
                    SettingsCard(
                        children: settingsWithDividers(context, [
                      for (final (k, title, values, d) in [
                        ('size', '正文字号', [14, 16, 18, 20, 22], 16),
                        ('range', '每日汇总天数', [1, 2, 3, 7, 14], 2)
                      ])
                        SettingsEntryRow(
                            icon: k == 'size'
                                ? Icons.format_size
                                : Icons.date_range_outlined,
                            title: title,
                            value: k == 'range'
                                ? '${options.number(k, d)} 天'
                                : '${options.number(k, d)}',
                            onTap: () async {
                              final n = await chooseSetting<int>(context,
                                  title: title,
                                  current: options.number(k, d),
                                  options: [
                                    for (final v in values)
                                      (v, k == 'range' ? '$v 天' : '$v')
                                  ]);
                              if (n != null && mounted) await save(k, n);
                            }),
                      ListTile(
                          leading: const Icon(Icons.bedtime_outlined),
                          title: const Text('消息免打扰'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const BriefSettingsPage(group: '显示')))),
                    ])),
                    const SettingsSectionLabel('拖动排序 · 点铃铛开关未读提醒'),
                    SettingsCard(children: [
                      if (order.isEmpty)
                        const ListTile(title: Text('暂未订阅栏目'))
                      else
                        ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: order.length,
                          onReorder: (from, to) =>
                              move(from, from < to ? to - 1 : to),
                          itemBuilder: (context, i) {
                            final id = order[i];
                            final muted = options.has('mute', id);
                            return Material(
                                key: ValueKey(id),
                                color: Colors.transparent,
                                child: Row(children: [
                                  Semantics(
                                      label: '调整${map[id]}的位置',
                                      onIncrease:
                                          i == 0 ? null : () => move(i, i - 1),
                                      onDecrease: i == order.length - 1
                                          ? null
                                          : () => move(i, i + 1),
                                      child: ReorderableDragStartListener(
                                          index: i,
                                          child: SizedBox.square(
                                              dimension: 48,
                                              child: Icon(
                                                  Icons.drag_indicator_rounded,
                                                  size: 21,
                                                  color:
                                                      context.textSecondary)))),
                                  Expanded(
                                      child: Text(map[id]!,
                                          style: TextStyle(
                                              fontSize: AppTheme.fontBody,
                                              color: context.textPrimary))),
                                  IconButton(
                                      tooltip: muted ? '开启未读提醒' : '关闭未读提醒',
                                      onPressed: () async {
                                        await options.flip('mute', id);
                                        if (mounted) setState(() {});
                                      },
                                      icon: Icon(
                                          muted
                                              ? Icons.notifications_off_outlined
                                              : Icons
                                                  .notifications_active_outlined,
                                          size: 20,
                                          color: muted
                                              ? context.textTertiary
                                              : context.actionColor)),
                                  const SizedBox(width: 4),
                                ]));
                          },
                        ),
                    ])
                  ])));
  }
}
