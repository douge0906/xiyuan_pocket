import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/notebook_store.dart';
import '../../widgets/empty_state_art.dart';
import '../../widgets/app_card.dart';
import '../../widgets/action_panel.dart';
import '../../widgets/style_chrome.dart';
import '../../theme/app_theme.dart';

Widget noteImage(String encoded, {double? width, double? height}) {
  final error = Semantics(
      label: '图片不可用',
      child: const EmptyArt(
          variant: EmptyArtVariant.note, size: 52, color: Color(0xFFAA94ED)));
  try {
    return Image.memory(base64Decode(encoded),
        width: width, height: height, errorBuilder: (_, __, ___) => error);
  } on FormatException {
    return error;
  }
}

Future<bool> _verify(
        BuildContext context, String title, String detail, String confirm,
        {bool danger = false}) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => ActionPanel(
            title: title,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(detail),
                  const SizedBox(height: 16),
                  FilledButton(
                      style: danger
                          ? FilledButton.styleFrom(
                              backgroundColor: c.dangerColor)
                          : null,
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(confirm))
                ]))) ??
    false;

Future<void> openNotebookData(BuildContext context) async {
  final command = await pickAction(
      context,
      '笔记备份',
      [
        panelItem('导出本机笔记', Icons.file_upload_outlined, id: 'out'),
        panelItem('导入并合并', Icons.file_download_outlined, id: 'in')
      ],
      caption: '明文文件含图片，不含草稿、历史或回收站，请妥善保管');
  if (command == null || !context.mounted) return;
  String message;
  try {
    if (command == 'out') {
      final notes = await NotebookStore.read();
      if (notes.isEmpty) {
        message = '还没有可导出的笔记';
      } else {
        final bytes = utf8.encode(NotebookStore.backup(notes));
        if (bytes.length > 12 * 1024 * 1024) {
          throw const FormatException('备份超过 12 MB，请分篇导出');
        }
        const name = 'xiyuan-notes.json';
        if (!context.mounted) return;
        final box = context.findRenderObject() as RenderBox?;
        await Share.shareXFiles(
            [XFile.fromData(bytes, mimeType: 'application/json', name: name)],
            fileNameOverrides: [name],
            sharePositionOrigin:
                box == null ? null : box.localToGlobal(Offset.zero) & box.size);
        return;
      }
    } else {
      final picked = await FilePicker.platform
          .pickFiles(withData: true, allowMultiple: false);
      if (picked == null) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null) throw const FormatException('无法读取文件');
      final data = NotebookStore.decodeBackup(bytes);
      final ids = {
        for (final n in [
          ...await NotebookStore.read(),
          ...await NotebookStore.hidden()
        ])
          n.id
      };
      final fresh = data.where((n) => !ids.contains(n.id)).toList();
      if (fresh.isEmpty) {
        message = '没有可新增的笔记';
      } else {
        if (!context.mounted ||
            !await _verify(
                context,
                '核对备份',
                '将新增 ${fresh.length} 条，同编号跳过 ${data.length - fresh.length} 条。本机内容保持不变。',
                '合并笔记')) {
          return;
        }
        message = '已合并 ${await NotebookStore.merge(fresh)} 条笔记';
      }
    }
  } catch (e) {
    message =
        e is FormatException ? '无法处理备份，请检查格式与大小（最多 12 MB）' : '操作失败，请检查文件与存储空间';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class NotebookArchive extends StatefulWidget {
  const NotebookArchive({super.key, required this.drafts, required this.edit});
  final bool drafts;
  final Future<void> Function(BuildContext, PocketNote) edit;
  @override
  State<NotebookArchive> createState() => _Archive();
}

class _Archive extends State<NotebookArchive> {
  List<PocketNote>? rows;
  final selected = <String>{};
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final notes = (await NotebookStore.hidden())
          .where((n) => n.draft == widget.drafts)
          .toList()
        ..sort((a, b) => b.updated.compareTo(a.updated));
      if (mounted) {
        setState(() {
          rows = notes;
          selected.clear();
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void toggle(PocketNote n) => setState(() {
        if (!selected.remove(n.id)) selected.add(n.id);
      });
  Future<void> _run(List<PocketNote> notes, bool purge) async {
    if (busy || notes.isEmpty) return;
    setState(() => busy = true);
    try {
      if (purge &&
          !await _verify(
              context, '永久删除', '选中的 ${notes.length} 条内容及附件将被移除，无法撤销。', '永久删除',
              danger: true)) {
        return;
      }
      await NotebookStore.batch(notes, purge: purge);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(purge ? '已永久删除' : '已恢复到记事本')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('操作失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _preview(PocketNote n) async {
    final choice = await showDialog<String>(
        context: context,
        builder: (c) => ActionPanel(
            title: n.heading.isEmpty ? '无标题' : n.heading,
            caption:
                [n.category, n.course].where((v) => v.isNotEmpty).join(' · '),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (n.image.isNotEmpty) noteImage(n.image, height: 140),
                  SelectableText(n.body),
                  const SizedBox(height: 14),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, 'restore'),
                      child: Text(widget.drafts ? '继续编辑为新笔记' : '恢复笔记')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, 'delete'),
                      child:
                          Text('永久删除', style: TextStyle(color: c.dangerColor)))
                ])));
    if (!mounted || choice == null) return;
    if (choice == 'restore' && widget.drafts) {
      await widget.edit(context, n);
      await _load();
      return;
    }
    await _run([n], choice == 'delete');
  }

  @override
  Widget build(BuildContext context) {
    final selectedRows =
        rows?.where((n) => selected.contains(n.id)).toList() ?? [];
    return StyledPageScaffold(
        appBar: AppBar(title: Text(widget.drafts ? '草稿箱' : '回收站'), actions: [
          if ((rows ?? []).isNotEmpty)
            TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          if (selected.length == rows!.length) {
                            selected.clear();
                          } else {
                            selected.addAll(rows!.map((n) => n.id));
                          }
                        }),
                child: Text(selected.length == rows!.length ? '取消全选' : '全选'))
        ]),
        body: SafeArea(
            child: Column(children: [
          if (busy) const LinearProgressIndicator(),
          Expanded(
              child: failed
                  ? Center(
                      child: TextButton(
                          onPressed: _load, child: const Text('重新读取')))
                  : rows == null
                      ? const Center(child: CircularProgressIndicator())
                      : rows!.isEmpty
                          ? AppEmptyState(
                              variant: widget.drafts
                                  ? EmptyArtVariant.note
                                  : EmptyArtVariant.box,
                              title: widget.drafts ? '暂无草稿' : '回收站是空的')
                          : ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: rows!.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, i) {
                                final n = rows![i];
                                return AppCard(
                                    radius: AppTheme.radiusLg,
                                    padding: EdgeInsets.zero,
                                    child: ListTile(
                                        leading: Checkbox(
                                            value: selected.contains(n.id),
                                            onChanged:
                                                busy ? null : (_) => toggle(n)),
                                        title: Text(
                                            n.heading.isEmpty
                                                ? '无标题'
                                                : n.heading,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                        subtitle: Text(
                                            [
                                              n.body,
                                              n.category,
                                              n.updated
                                                  .toLocal()
                                                  .toString()
                                                  .substring(0, 16)
                                            ]
                                                .where((v) => v.isNotEmpty)
                                                .join(' · '),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis),
                                        onTap: busy
                                            ? null
                                            : () => selected.isEmpty
                                                ? _preview(n)
                                                : toggle(n)));
                              })),
          if (selectedRows.isNotEmpty)
            Wrap(alignment: WrapAlignment.center, children: [
              if (!widget.drafts)
                TextButton(
                    onPressed: busy ? null : () => _run(selectedRows, false),
                    child: Text('恢复 ${selectedRows.length} 条')),
              TextButton(
                  onPressed: busy ? null : () => _run(selectedRows, true),
                  child: Text('永久删除 ${selectedRows.length} 条',
                      style: TextStyle(color: context.dangerColor)))
            ])
        ])));
  }
}
