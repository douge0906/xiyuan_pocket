import '../widgets/style_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/chaoxing/chaoxing_sync_service.dart';
import '../services/course_storage.dart';
import '../services/daily_updates.dart';
import '../services/login_prefetch_service.dart';
import '../services/login_sync_progress.dart';
import '../services/sync_policy.dart';
import '../services/storage_service.dart';
import '../widgets/settings_rows.dart';

class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key});
  @override
  State<SyncSettingsPage> createState() => _SyncPage();
}

class _SyncPage extends State<SyncSettingsPage> {
  SyncPolicy? policy;
  bool course = false, cx = false;
  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_load);
    LoginPrefetchService.busy.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_load);
    LoginPrefetchService.busy.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SyncPolicy.load();
    await p.includeSnapshots();
    final s = await CourseStorage.loadDisplaySettings();
    final enabled = await ChaoxingSyncService.enabled();
    if (mounted && p.current) {
      setState(() {
        policy = p;
        course = s['autoUpdateOnLaunch'] != false;
        cx = enabled;
      });
    }
  }

  Future<void> _launch(String id, bool v) async {
    if (id == 'courses') {
      final display = await CourseStorage.loadDisplaySettings();
      await CourseStorage.saveDisplaySettings(
          {...display, 'autoUpdateOnLaunch': v});
    } else if (id == SyncPolicy.learning) {
      await ChaoxingSyncService.setEnabled(v);
    } else {
      await policy!.toggle('launch_$id', v);
    }
    await _load();
  }

  Future<void> _run(Set<String> selected) async {
    if (LoginPrefetchService.busy.value || policy?.current != true) return;
    final owner = await StorageService.accountOwner();
    if (!mounted) return;
    if (owner == null && selected.any((id) => id != SyncPolicy.learning)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先登录学校账号')));
      return;
    }
    await LoginPrefetchService.selected(
        ProviderScope.containerOf(context, listen: false),
        manual: selected);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = policy;
    final busy = LoginPrefetchService.busy.value;
    final labels = SyncPolicy.labels;
    final failed = labels.keys.where((k) => p?.failed(k) == true).toSet();
    return StyledPageScaffold(
        appBar: AppBar(
            backgroundColor: context.styledBarColor,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text('数据同步')),
        body: SafeArea(
            child: p == null || !p.current
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(16), children: [
                    if (!kIsWeb)
                      SettingsCard(children: [
                        SwitchListTile(
                            title: const Text('仅在 Wi-Fi 下自动同步'),
                            value: p.flag('wifi'),
                            onChanged: (v) async {
                              await p.toggle('wifi', v);
                              await _load();
                            })
                      ]),
                    const SizedBox(height: 8),
                    Text(kIsWeb
                        ? '浏览器无法可靠判断 Wi-Fi。电费请到详情页手动更新。'
                        : '自动同步按登录或打开应用触发，手动更新不受网络偏好限制。'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, children: [
                      FilledButton(
                          onPressed:
                              busy ? null : () => _run(labels.keys.toSet()),
                          child: const Text('全部同步')),
                      if (failed.isNotEmpty)
                        OutlinedButton(
                            onPressed: busy ? null : () => _run(failed),
                            child: Text('重试失败项（${failed.length}）')),
                    ]),
                    if (busy)
                      ValueListenableBuilder<List<LoginSyncItem>>(
                          valueListenable: LoginSyncProgress.notifier,
                          builder: (_, items, child) => Column(children: [
                                const LinearProgressIndicator(),
                                Text(items
                                        .where((e) =>
                                            e.status == LoginSyncStatus.running)
                                        .firstOrNull
                                        ?.step
                                        .action ??
                                    '正在同步…')
                              ])),
                    const SizedBox(height: 10),
                    for (final entry in labels.entries)
                      _entry(p, entry.key, entry.value, busy)
                  ])));
  }

  Widget _entry(SyncPolicy p, String id, String title, bool busy) {
    final time = p.last(id);
    final last = time == null ? '暂无成功记录' : updateTime(time);
    const options = [
      (0, '每次'),
      (30, '30 分钟'),
      (60, '1 小时'),
      (360, '6 小时'),
      (720, '12 小时'),
      (1440, '每天')
    ];
    return SettingsGroupCard(
        warning: p.failed(id),
        icon: switch (id) {
          'courses' => Icons.calendar_view_week_rounded,
          'grades' => Icons.bar_chart_rounded,
          'exams' => Icons.assignment_outlined,
          'textbooks' => Icons.menu_book_outlined,
          'card' => Icons.credit_card_rounded,
          'elec' => Icons.bolt_rounded,
          'study' => Icons.school_outlined,
          _ => Icons.checklist_rounded
        },
        title: Text(title),
        subtitle: Text('${p.failed(id) ? '上次失败 · ' : ''}$last'),
        children: [
          SwitchListTile(
              title: const Text('登录时同步'),
              value: p.login(id),
              onChanged: (v) async {
                await p.toggle('login_$id', v);
                await _load();
              }),
          SwitchListTile(
              title:
                  Text(id == SyncPolicy.learning ? '打开应用及回到首页时同步' : '打开应用时同步'),
              value: id == 'courses'
                  ? course
                  : id == SyncPolicy.learning
                      ? cx
                      : p.flag('launch_$id'),
              onChanged: (v) => _launch(id, v)),
          ListTile(
              title: const Text('打开时最短间隔'),
              subtitle:
                  Text(options.firstWhere((e) => e.$1 == p.interval(id)).$2),
              onTap: () async {
                final value = await chooseSetting<int>(context,
                    title: '打开时最短间隔',
                    current: p.interval(id),
                    options: options);
                if (value != null) {
                  await p.prefs.setInt(p.key('interval_$id'), value);
                  await _load();
                }
              }),
          TextButton.icon(
              onPressed: busy ? null : () => _run({id}),
              icon: const Icon(Icons.sync),
              label: const Text('立即同步'))
        ]);
  }
}
