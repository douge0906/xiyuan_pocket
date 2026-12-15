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
  @override
  void initState() {
    super.initState();
    InboxPrefs.load().then((v) {
      if (mounted) setState(() => p = v);
    });
  }

  Future<void> save(String k, Object v) async {
    await p!.put(k, v);
    if (mounted) setState(() {});
  }

  Future<void> edit(String k, String label) async {
    var text = p!.list(k).join('，');
    final v = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Row(children: [
                  Expanded(child: Text(label)),
                  const CloseButton()
                ]),
                content: TextFormField(
                    initialValue: text,
                    decoration: const InputDecoration(hintText: '多个词用逗号隔开'),
                    onChanged: (v) => text = v,
                    maxLines: 3),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, text),
                      child: const Text('保存'))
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
    final channels = MessageChannelService.allChannels.toList();
    final map = {for (final c in channels) c.id: c.name};
    final order = {
      ...?options?.list('order').where(map.containsKey),
      ...map.keys
    }.toList();
    return Scaffold(
        appBar: AppBar(title: const Text('阅读与栏目')),
        body: SafeArea(
            child: options == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(12), children: [
                    for (final (k, name) in [
                      ('follow', '关注关键词'),
                      ('block', '屏蔽关键词')
                    ])
                      ListTile(
                          title: Text(name),
                          subtitle: Text(options.list(k).isEmpty
                              ? '不限'
                              : options.list(k).join('、')),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => edit(k, name)),
                    for (final (k, title, values, d) in [
                      ('size', '正文字号', [14, 16, 18, 20, 22], 16),
                      ('range', '每日汇总天数', [1, 2, 3, 7, 14], 2)
                    ])
                      ListTile(
                          title: Text(title),
                          trailing: DropdownButton<int>(
                              value: options.number(k, d),
                              items: [
                                for (final n in values)
                                  DropdownMenuItem(value: n, child: Text('$n'))
                              ],
                              onChanged: (v) => save(k, v!))),
                    ListTile(
                        title: const Text('消息免打扰'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    const BriefSettingsPage(group: '显示')))),
                    const Divider(),
                    const Text('栏目顺序与未读提醒 · 仅影响已订阅栏目'),
                    for (final (i, id) in order.indexed)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(map[id]!),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                tooltip: '上移',
                                onPressed: i == 0
                                    ? null
                                    : () {
                                        order.insert(i - 1, order.removeAt(i));
                                        save('order', order);
                                      },
                                icon: const Icon(Icons.arrow_upward)),
                            IconButton(
                                tooltip: '下移',
                                onPressed: i == order.length - 1
                                    ? null
                                    : () {
                                        order.insert(i + 1, order.removeAt(i));
                                        save('order', order);
                                      },
                                icon: const Icon(Icons.arrow_downward)),
                            IconButton(
                                tooltip: '未读提醒',
                                onPressed: () async {
                                  await options.flip('mute', id);
                                  if (mounted) setState(() {});
                                },
                                icon: Icon(options.has('mute', id)
                                    ? Icons.notifications_off_outlined
                                    : Icons.notifications_active_outlined))
                          ]))
                  ])));
  }
}
