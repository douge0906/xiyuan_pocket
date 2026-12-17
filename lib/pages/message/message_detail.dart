import '../../widgets/action_panel.dart';
import '../study_links.dart';
import '../../services/inbox_prefs.dart';
import 'dart:convert';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/message.dart';
import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/markdown_body.dart';

import '../../widgets/state_views.dart';

/// 详情加载器。由调用方注入（通常是 `MessageRepository.loadDetail`），
/// 这样详情页不必认识仓库、也不必认识任何一种抓取器。
typedef MessageDetailLoader = Future<MessageDetail?> Function(Message message);

/// 消息详情页 —— **所有消息源共用的一页**。
///
/// 重构前有两个几乎一样的详情页（`SchoolNoticeDetailPage`、
/// `CampusInfoDetailPage`），各写各的排版与加载：一个带「复制全文」、
/// 另一个带右上角「查看原文」；正文取不到时的提示也不一样。
/// 现在合并成这一页，两个源的条目点进来看到的是同一个页面。
///
/// 【失败与空分开】[MessageDetailLoader] 返回 `null` = 抓取失败
/// （不是「没有正文」）。失败时页面顶部给一行提示并保留列表里已有的
/// 标题/日期，绝不留白。
class MessageDetailPage extends StatefulWidget {
  final Message message;

  /// 来源名（如「教务处」），用作 AppBar 标题。
  final String sourceName;

  final MessageDetailLoader loader;

  const MessageDetailPage({
    super.key,
    required this.message,
    required this.sourceName,
    required this.loader,
  });

  @override
  State<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends State<MessageDetailPage> {
  MessageDetail? _detail;

  /// 抓取失败（`loadDetail` 返回 null 或抛异常）。
  bool _failed = false;
  bool _loading = true;
  InboxPrefs? options;
  Future<void> action(String key) async {
    final m = widget.message;
    if (key == 'todo') {
      await openTodoDraft(context, title: m.title, note: m.url);
      return;
    }
    if (key == 'date') {
      final now = DateTime.now();
      final d = await showDatePicker(
          context: context,
          firstDate: DateTime(now.year - 1),
          lastDate: DateTime(now.year + 5));
      if (d == null) return;
      String date(DateTime v) =>
          v.toIso8601String().substring(0, 10).replaceAll('-', '');
      String esc(String v) => v
          .replaceAll('\\', '\\\\')
          .replaceAll('\r', '')
          .replaceAll('\n', '\\n')
          .replaceAll(',', '\\,')
          .replaceAll(';', '\\;');
      final data = [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'PRODID:-//Pocket//Notice//CN',
        'BEGIN:VEVENT',
        'UID:${m.key.hashCode}-${date(d)}@pocket',
        'DTSTAMP:${now.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '')}Z',
        'DTSTART;VALUE=DATE:${date(d)}',
        'DTEND;VALUE=DATE:${date(DateTime(d.year, d.month, d.day + 1))}',
        'SUMMARY:${esc(m.title)}',
        'DESCRIPTION:${esc(m.url)}',
        'END:VEVENT',
        'END:VCALENDAR',
        ''
      ].join('\r\n');
      const name = '校园通知.ics';
      try {
        await Share.shareXFiles([
          XFile.fromData(utf8.encode(data),
              mimeType: 'text/calendar', name: name)
        ], fileNameOverrides: [
          name
        ]);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('日历文件导出失败')));
        }
      }
      return;
    }
    await options?.toggle(key, m);
    if (mounted && options?.current == true) {
      setState(() {});
      final saved = options!.saved(key).contains(m);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content:
                Text('${saved ? '已' : '已取消'}${key == 'fav' ? '收藏' : '置顶'}')));
    }
  }

  @override
  void initState() {
    super.initState();
    InboxPrefs.load().then((v) {
      if (mounted) setState(() => options = v);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    MessageDetail? d;
    var failed = false;
    try {
      d = await widget.loader(widget.message);
      failed = d == null;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _detail = d;
      _failed = failed;
      _loading = false;
    });
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.tr('无法打开该链接'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mainText = context.textPrimary;
    final subText = context.textSecondary;

    // 标题/日期/链接都以**列表项**为准：详情抓失败时它们照样在，
    // 用户不会看到一个空白页。详情抓到了就用详情里的更新值。
    final title = _detail?.title.isNotEmpty == true
        ? _detail!.title
        : widget.message.title;
    final date =
        _detail?.date.isNotEmpty == true ? _detail!.date : widget.message.date;
    final url =
        _detail?.url.isNotEmpty == true ? _detail!.url : widget.message.url;
    final author = (_detail?.author ?? '').trim();
    final content = (_detail?.content ?? '').trim();
    final attachments = _detail?.attachments ?? const [];

    return StyledPageScaffold(
      appBar: AppBar(
        backgroundColor: context.designStyle.isClassic
            ? context.scaffoldColor
            : Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.sourceName,
            style: const TextStyle(
                fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
        actions: [
          if (options != null)
            IconButton(
                tooltip: '消息操作',
                icon: Icon(options!.saved('fav').contains(widget.message)
                    ? Icons.star_rounded
                    : Icons.more_horiz_rounded),
                onPressed: () async {
                  final value = await pickAction(
                      context,
                      '消息操作',
                      [
                        for (final (key, label, icon) in [
                          ('fav', '收藏', Icons.star_outline_rounded),
                          ('pin', '置顶', Icons.push_pin_outlined)
                        ])
                          panelItem(
                              options!.saved(key).contains(widget.message)
                                  ? '取消$label'
                                  : label,
                              icon,
                              id: key),
                        panelItem('添加待办', Icons.add_task, id: 'todo'),
                        panelItem('添加到日历', Icons.calendar_month_outlined,
                            id: 'date')
                      ],
                      groupAt: 2);
                  if (value != null && mounted) await action(value);
                }),
          IconButton(
            tooltip: S.tr('复制全文'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: '$title\n\n$content'));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(S.tr('已复制全文'))),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
        ],
      ),
      body: _loading
          ? const LoadingState()
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.4,
                      fontWeight: FontWeight.bold,
                      color: mainText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 13, color: subText),
                      const SizedBox(width: 4),
                      Text(
                        date.isNotEmpty ? date : S.tr('日期未知'),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall, color: subText),
                      ),
                      if (author.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            author,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall, color: subText),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: context.borderColor),
                  const SizedBox(height: 18),

                  // 正文
                  if (content.isNotEmpty)
                    MarkdownBody(
                      fontSize: options?.number('size', 16).toDouble() ?? 16,
                      data: content,
                      textColor: context.textPrimary,
                      linkColor: context.actionColor,
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _failed
                              ? S.tr('正文获取失败，请稍后重试或查看原文。')
                              : S.tr('正文未获取到。\n可点下方「查看原文」在浏览器中打开。'),
                          style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            height: 1.7,
                            color: context.textSecondary,
                          ),
                        ),
                        if (_failed) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text(S.tr('重新加载')),
                          ),
                        ],
                      ],
                    ),

                  // 附件
                  if (attachments.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(S.tr('附件'),
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                            color: mainText)),
                    const SizedBox(height: 10),
                    ...attachments.map(_attachmentRow),
                  ],

                  // 查看原文
                  if (url.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => _openLink(url),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: Text(S.tr('查看原文')),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor,
                          foregroundColor: AppTheme.onPrimaryColor,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusMd),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  /// 附件行复用当前风格的卡片和点击反馈。
  Widget _attachmentRow(Map<String, dynamic> a) {
    final name = (a['name'] ?? a['url'] ?? S.tr('附件')).toString();
    final url = (a['url'] ?? '').toString();
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      radius: AppTheme.radiusMd,
      bordered: true,
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: url.isNotEmpty ? () => _openLink(url) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.attachment_rounded,
                    size: 20, color: context.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.open_in_new_rounded,
                    size: 18, color: context.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
