import '../widgets/feature_tip.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../widgets/action_panel.dart';
import '../widgets/settings_rows.dart';
import '../widgets/style_chrome.dart';
import '../theme/app_theme.dart';
import '../repositories/todo_repository.dart';
import '../services/notebook_store.dart';
import '../services/todo_transfer.dart';
import '../services/course_transfer_service.dart';
import '../services/course_storage.dart';
import 'tools/notebook_archive.dart';
import 'tools/notebook_page.dart';
import 'study_links.dart';
import 'sync_settings_page.dart';

class LocalDataPage extends StatefulWidget {
  const LocalDataPage({super.key});
  @override
  State<LocalDataPage> createState() => _DataPage();
}

class _DataPage extends State<LocalDataPage> {
  bool busy = false;
  String? notes, todos, tables;
  final repo = TodoRepository.instance;
  @override
  void initState() {
    super.initState();
    _load();
  }

  int seq = 0;
  Future<void> _load() async {
    final id = ++seq;
    Future<String> count(Future<int> amount, String unit) async {
      try {
        return '${await amount} $unit';
      } catch (_) {
        return '读取失败';
      }
    }

    final n = await count(NotebookStore.read().then((v) => v.length), '条');
    final t = await count(
        repo.getAll().then((v) => v.where(TodoTransfer.manual).length), '条');
    final c =
        await count(CourseStorage.loadTables().then((v) => v.length), '份');
    if (mounted && id == seq) {
      setState(() {
        notes = n;
        todos = t;
        tables = c;
      });
    }
  }

  void toast(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      toast(e is FormatException ? '格式不符或文件过大，请选择应用导出的备份' : '操作失败，请检查文件和存储空间');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _load();
      }
    }
  }

  Future<void> _todos() async {
    final action = await pickAction(
        context,
        '手动待办',
        [
          panelItem('导出手动待办', Icons.file_upload_outlined, id: 'out'),
          panelItem('导入并合并', Icons.file_download_outlined, id: 'in')
        ],
        caption: '保留清单、分类和提醒时间。课程与学习通自动生成的待办不参与备份。');
    if (action == null || !mounted) return;
    final current = (await repo.getAll()).where(TodoTransfer.manual).toList();
    if (!mounted) return;
    if (action == 'out') {
      if (current.isEmpty) {
        toast('暂无手动待办');
        return;
      }
      final bytes = utf8.encode(TodoTransfer.encode(current));
      if (bytes.length > 4 * 1024 * 1024) {
        toast('文件超过 4 MB，请整理后再试');
        return;
      }
      const name = 'xiyuan-todos.json';
      final box = context.findRenderObject() as RenderBox?;
      await Share.shareXFiles(
          [XFile.fromData(bytes, name: name, mimeType: 'application/json')],
          fileNameOverrides: [name],
          sharePositionOrigin:
              box == null ? null : box.localToGlobal(Offset.zero) & box.size);
      return;
    }
    final result = await FilePicker.platform
        .pickFiles(withData: true, allowMultiple: false);
    if (result == null || !mounted) return;
    final data = TodoTransfer.decode(result.files.single.bytes ?? []);
    final keys = current.map((t) => t.compositeKey).toSet();
    final fresh = data.where((t) => !keys.contains(t.compositeKey)).toList();
    if (fresh.isEmpty) {
      toast('没有可新增的待办');
      return;
    }
    final reminders = fresh.where((t) => t.reminderTime != null).length;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => ActionPanel(
            title: '核对待办',
            caption:
                '将新增 ${fresh.length} 条，跳过 ${data.length - fresh.length} 条重复项。其中 $reminders 条带提醒。',
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final task in fresh.take(5))
                    Text('${task.dayKey} · ${task.title}',
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (fresh.length > 5) Text('另有 ${fresh.length - 5} 条'),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('合并并恢复提醒'))
                ])));
    if (ok != true || !mounted) return;
    if (reminders > 0) await repo.ensureNotificationPermission();
    final count = await repo.mergeMissing(fresh);
    todoChanges.value++;
    toast('已新增 $count 条待办');
  }

  @override
  Widget build(BuildContext context) => StyledPageScaffold(
      appBar: AppBar(title: const Text('本机数据与备份')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        if (busy) const LinearProgressIndicator(),
        const SettingsSectionLabel('本机备份'),
        SettingsCard(
            children: settingsWithDividers(context, [
          FeatureTip(FeatureHelp.backup, child: SettingsEntryRow(
              icon: Icons.edit_note,
              title: '笔记备份与导入',
              value: notes,
              onTap: busy ? null : () => _run(() => openNotebookData(context)))),
          SettingsEntryRow(
              icon: Icons.task_alt,
              title: '手动待办',
              value: todos,
              onTap: busy ? null : () => _run(_todos)),
          SettingsEntryRow(
              icon: Icons.calendar_view_week_outlined,
              title: '导出课表与外观',
              value: tables,
              onTap: busy
                  ? null
                  : () => _run(() async {
                        await CourseTransferService.exportBundle();
                      }))
        ])),
        Padding(
            padding: const EdgeInsets.all(12),
            child: Text('备份为明文文件，请保存在可信位置。笔记和待办仅新增缺少的记录。恢复课表请前往课表设置。',
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: AppTheme.fontSmall))),
        const SettingsSectionLabel('恢复与同步'),
        SettingsCard(
            children: settingsWithDividers(context, [
          for (final drafts in [true, false])
            SettingsEntryRow(
                icon: drafts ? Icons.drafts_outlined : Icons.delete_outline,
                title: drafts ? '草稿箱' : '回收站',
                onTap: busy
                    ? null
                    : () => _run(() async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => NotebookArchive(
                                      drafts: drafts,
                                      edit: (c, n) =>
                                          openNotebookEditor(c, note: n))));
                        })),
          SettingsEntryRow(
              icon: Icons.sync,
              title: '数据同步',
              onTap: busy
                  ? null
                  : () => _run(() async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const SyncSettingsPage()));
                      }))
        ]))
      ])));
}
