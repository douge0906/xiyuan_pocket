import '../widgets/entry_dialog.dart';
import '../theme/app_theme.dart';
import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';
import '../services/brief_prefs.dart';
import '../services/storage_service.dart';
import '../widgets/settings_rows.dart';
import 'weather_settings_page.dart';

class BriefSettingsPage extends StatefulWidget {
  const BriefSettingsPage({super.key, this.group = '学业'});
  final String group;
  @override
  State<BriefSettingsPage> createState() => _BriefSettings();
}

class _BriefSettings extends State<BriefSettingsPage> {
  BriefPrefs? p;
  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(load);
    load();
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    final next = await BriefPrefs.load();
    if (mounted) setState(() => p = next);
  }

  Future<void> set(String id, int value) async {
    await p!.set(id, value);
    if (mounted) setState(() {});
  }

  Widget option(String id, String title, List<(int, String)> values) =>
      ListTile(
          title: Text(title),
          subtitle: Text(values.firstWhere((e) => e.$1 == p![id]).$2),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final v = await chooseSetting<int>(context,
                title: title, current: p![id], options: values);
            if (v != null && mounted) await set(id, v);
          });
  Widget amount(String id, String label) => ListTile(
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      subtitle: Text(p![id] == 0 ? '关闭' : '不高于 ${p![id]} 元'),
      onTap: () async {
        int? result = p![id];
        final value = await showDialog<int>(
            context: context,
            builder: (ctx) => StatefulBuilder(builder: (context, update) {
                  final ok = result != null && result! >= 0 && result! <= 9999;
                  return EntryDialog(
                      title: label,
                      action: '确定',
                      error: ok ? null : '请输入 0 至 9999 的整数',
                      onSave: () {
                        if (ok) Navigator.pop(ctx, result);
                      },
                      children: [
                        TextFormField(
                            initialValue: result.toString(),
                            keyboardType: TextInputType.number,
                            decoration: EntryDialog.field(context, '金额（元）')
                                .copyWith(helperText: '设为 0 关闭提醒'),
                            onChanged: (v) =>
                                update(() => result = int.tryParse(v))),
                      ]);
                }));
        if (mounted && value != null) await set(id, value);
      });
  Widget time(String id, String title) {
    final t = p![id], v = TimeOfDay(hour: t ~/ 60, minute: t % 60);
    return ListTile(
        title: Text(title),
        trailing: Text(v.format(context)),
        onTap: () async {
          final r = await showTimePicker(context: context, initialTime: v);
          if (r != null && mounted) await set(id, r.hour * 60 + r.minute);
        });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = p;
    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text('锡小鹿提醒')),
        body: SafeArea(
            child: prefs == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(12), children: [
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: Text('在首页和每日消息查看，内容随本机同步更新。',
                            style: TextStyle(
                                fontSize: 13, color: context.textSecondary))),
                    SettingsGroupCard(
                        icon: Icons.school_outlined,
                        title: const Text('学业'),
                        initiallyExpanded: widget.group == '学业',
                        children: [
                          option('grade', '成绩更新', const [
                            (-1, '关闭'),
                            (0, '仅数量'),
                            (1, '显示课程名'),
                            (2, '显示课程名和分数')
                          ]),
                          option('exam', '考试倒计时', [
                            (0, '关闭'),
                            for (final n in [3, 7, 14, 30]) (n, '未来 $n 天')
                          ]),
                          option('work', '学习通作业',
                              const [(0, '关闭'), (1, '今天截止'), (2, '未来 24 小时')])
                        ]),
                    SettingsGroupCard(
                        icon: Icons.account_balance_wallet_outlined,
                        title: const Text('校园生活'),
                        initiallyExpanded: widget.group == '校园生活',
                        children: [
                          amount('elec', '电费低余额'),
                          option('days', '预计剩余用电', [
                            (0, '关闭'),
                            for (final n in [1, 3, 5, 7]) (n, '不超过 $n 天')
                          ]),
                          amount('card', '一卡通低余额'),
                          ListTile(
                              title: const Text('校园天气'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const WeatherSettingsPage())))
                        ]),
                    SettingsGroupCard(
                        icon: Icons.bedtime_outlined,
                        title: const Text('显示与免打扰'),
                        initiallyExpanded: widget.group == '显示',
                        children: [
                          option('auto', '处理提醒',
                              const [(0, '手动隐藏'), (1, '查看后自动隐藏')]),
                          ListTile(
                              title: const Text('恢复已隐藏的提醒'),
                              onTap: () async {
                                await prefs.restore();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已恢复')));
                                }
                              }),
                          SwitchListTile(
                              title: const Text('消息免打扰'),
                              subtitle: const Text(
                                  '时段内隐藏每日消息中的个人提醒及未读提示，仍可主动查看。课程和待办闹钟不受影响。'),
                              value: prefs['start'] >= 0,
                              onChanged: (v) => set('start', v ? 1320 : -1)),
                          if (prefs['start'] >= 0) ...[
                            time('start', '开始'),
                            time('end', '结束（同一时间为全天）')
                          ]
                        ])
                  ])));
  }
}
