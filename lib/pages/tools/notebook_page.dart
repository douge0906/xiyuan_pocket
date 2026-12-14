import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/notebook_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/coach_tip.dart';

class NotebookPage extends StatefulWidget {
  const NotebookPage({super.key});

  @override
  State<NotebookPage> createState() => _NotebookPageState();
}

class _NotebookPageState extends State<NotebookPage> {
  final _search = TextEditingController();
  List<PocketNote>? _notes;
  bool _failed = false;
  String _query = '';
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _update(NotebookStore.read());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<bool> _update(Future<List<PocketNote>> result) async {
    try {
      final notes = await result;
      if (!mounted) return false;
      setState(() {
        _notes = notes;
        _failed = false;
      });
      return true;
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(S.tr(_notes == null ? '未能读取记事，请重试' : '未能保存，请刷新后重试'))));
      }
      return false;
    }
  }

  Future<void> _edit([PocketNote? note]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) => _NoteEditor(
                note: note,
                save: (title, content) async {
                  final notes = await NotebookStore.save(content,
                      title: title, existing: note);
                  if (mounted) setState(() => _notes = notes);
                },
              )),
    );
    if (mounted && saved == true) _clearSearch();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _remove(PocketNote note) async {
    final removed = await _update(NotebookStore.remove(note));
    if (!mounted || !removed) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(S.tr('已删除记事')),
        action: SnackBarAction(
            label: S.tr('撤销'),
            onPressed: () {
              if (mounted) _update(NotebookStore.restore(note));
            }),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    final visible = notes
            ?.where((note) =>
                note.heading.toLowerCase().contains(_query) ||
                note.body.toLowerCase().contains(_query))
            .toList() ??
        [];
    return Stack(children: [
      StyledPageScaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text(S.tr('记事本')),
          actions: [
            IconButton(
              tooltip: S.tr(_searching ? '关闭搜索' : '搜索记事'),
              icon:
                  Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
              onPressed: () {
                if (_searching) _clearSearch();
                setState(() => _searching = !_searching);
              },
            ),
          ],
        ),
        floatingActionButton: notes == null
            ? null
            : FloatingActionButton.extended(
                shape: const StadiumBorder(),
                elevation: 1,
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: AppTheme.onPrimaryColor,
                onPressed: () => _edit(),
                label: Text(S.tr('新建笔记')),
                icon: const Icon(Icons.add_rounded)),
        body: SafeArea(
            child: notes == null
                ? Center(
                    child: _failed
                        ? TextButton(
                            onPressed: () => _update(NotebookStore.read()),
                            child: Text(S.tr('重试')))
                        : const CircularProgressIndicator())
                : Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            S.trArgs('{n} 条记事 · 仅本机', {'n': notes.length}),
                            style: TextStyle(
                                color: context.textSecondary,
                                fontSize: AppTheme.fontSmall)),
                      ),
                    ),
                    if (_searching)
                      Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: TextField(
                            controller: _search,
                            autofocus: true,
                            onChanged: (value) => setState(
                                () => _query = value.toLowerCase().trim()),
                            decoration: InputDecoration(
                              hintText: S.tr('搜索记事'),
                              filled: true,
                              fillColor: context.cardColor,
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      onPressed: _clearSearch,
                                      tooltip: S.tr('清空'),
                                      icon: const Icon(Icons.close_rounded)),
                              border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusLg),
                                  borderSide: BorderSide.none),
                            ),
                          )),
                    Expanded(
                        child: visible.isEmpty
                            ? Center(
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.edit_note_rounded,
                                              size: 40,
                                              color: context.textTertiary),
                                          const SizedBox(height: 12),
                                          Text(
                                              S.tr(_query.isEmpty
                                                  ? '班会、考试、报告，随手记在这里'
                                                  : '没有找到相关记事'),
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  color:
                                                      context.textSecondary)),
                                          if (_query.isEmpty)
                                            Text(S.tr('仅保存在本机'),
                                                style: TextStyle(
                                                    fontSize:
                                                        AppTheme.fontCaption,
                                                    color:
                                                        context.textTertiary)),
                                        ])))
                            : ListView.separated(
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 16, 100),
                                itemCount: visible.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) =>
                                    _card(visible[index]),
                              )),
                  ])),
      ),
      if (notes != null)
        const FirstUseTip(
          id: 'notebook_page',
          title: '新建一页笔记',
          message: '写好标题和正文后点完成，笔记会以卡片显示。常用的笔记可以置顶。',
          bottom: true,
          inset: 60,
        ),
    ]);
  }

  Widget _card(PocketNote note) {
    final time = note.updated;
    String two(int value) => value.toString().padLeft(2, '0');
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(time);
    final date = day == today
        ? S.tr('今天')
        : day == DateUtils.addDaysToDate(today, -1)
            ? S.tr('昨天')
            : '${time.year == today.year ? "" : "${time.year}/"}${time.month}/${time.day}';
    final stamp = '$date  ${two(time.hour)}:${two(time.minute)}';
    return GestureDetector(
      key: ValueKey(note.id),
      behavior: HitTestBehavior.opaque,
      onTap: () => _edit(note),
      child: AppCard(
        bordered: true,
        color: note.pinned
            ? Color.alphaBlend(
                AppTheme.warning.withValues(alpha: context.isDark ? .13 : .075),
                context.cardColor)
            : context.cardColor,
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 2),
        radius: AppTheme.radiusLg,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(note.heading.isEmpty ? S.tr('无标题') : note.heading,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: AppTheme.fontTitle,
                        color: context.textPrimary))),
            IconButton(
                tooltip: S.tr(note.pinned ? '取消置顶' : '置顶'),
                color:
                    note.pinned ? context.actionColor : context.textTertiary,
                icon: Icon(
                    note.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 19),
                onPressed: () => _update(NotebookStore.togglePin(note))),
          ]),
          if (note.body.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(note.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        height: 1.5,
                        color: context.textSecondary,
                        fontSize: AppTheme.fontBody))),
          Row(children: [
            Expanded(
                child: Text(stamp,
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption,
                        color: context.textTertiary))),
            PopupMenuButton<String>(
              tooltip: S.tr('更多'),
              icon:
                  Icon(Icons.more_horiz_rounded, color: context.textSecondary),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'delete',
                    child: Text(S.tr('删除'),
                        style: TextStyle(color: context.dangerColor))),
              ],
              onSelected: (_) => _remove(note),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.note, required this.save});
  final PocketNote? note;
  final Future<void> Function(String, String) save;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _title = TextEditingController(text: widget.note?.heading);
  late final _text = TextEditingController(text: widget.note?.body);
  bool _saving = false;
  bool _discard = false;
  bool _failed = false;

  bool get _dirty =>
      _text.text.trim() != (widget.note?.body ?? '') ||
      _title.text.trim() != (widget.note?.heading ?? '');
  bool get _empty => _title.text.trim().isEmpty && _text.text.trim().isEmpty;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_saving || _discard) return;
    if (_dirty) {
      _discard = true;
      final leave = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: ctx.cardColor,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: ctx.borderColor)),
          title: Row(children: [
            Expanded(child: Text(S.tr('放弃更改？'))),
            IconButton(
                tooltip: S.tr('关闭'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(ctx, false)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(S.tr('放弃更改'),
                    style: TextStyle(color: ctx.dangerColor))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(S.tr('继续编辑'))),
          ],
        ),
      );
      _discard = false;
      if (!mounted || leave != true) return;
    }
    Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_saving || _empty) return;
    setState(() => _saving = true);
    try {
      await widget.save(_title.text, _text.text);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
        canPop: !_dirty && !_saving,
        onPopInvokedWithResult: (popped, result) {
          if (!popped) _close();
        },
        child: Scaffold(
          backgroundColor: context.cardColor,
          appBar: AppBar(
            backgroundColor: context.cardColor,
            scrolledUnderElevation: 0,
            leading: IconButton(
                tooltip: S.tr('关闭'),
                onPressed: _close,
                icon: const Icon(Icons.close_rounded)),
            title: Text(S.tr(widget.note == null ? '新建笔记' : '编辑记事')),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _saving || _empty || !_dirty ? null : _save,
                  child: Text(S.tr('完成')),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(children: [
                TextField(
                  controller: _title,
                  readOnly: _saving,
                  autofocus: widget.note == null,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                      fontSize: AppTheme.fontHeading,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary),
                  decoration: InputDecoration(
                      hintText: S.tr('标题'), border: InputBorder.none),
                ),
                Divider(height: 16, color: context.borderColor),
                Expanded(
                  child: TextField(
                    controller: _text,
                    readOnly: _saving,
                    onChanged: (_) => setState(() {}),
                    minLines: null,
                    maxLines: null,
                    expands: true,
                    keyboardType: TextInputType.multiline,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                        height: 1.7,
                        fontSize: AppTheme.fontBody,
                        color: context.textPrimary),
                    decoration: InputDecoration(
                      hintText: S.tr('开始记录…'),
                      border: InputBorder.none,
                      errorText: _failed ? S.tr('未能保存，请重试') : null,
                    ),
                  ),
                ),
                Row(children: [
                  Icon(Icons.phone_android_rounded,
                      size: 14, color: context.textSecondary),
                  const SizedBox(width: 6),
                  Text(S.tr('仅保存在本机'),
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.textSecondary)),
                ]),
              ]),
            ),
          ),
        ),
      );
}
