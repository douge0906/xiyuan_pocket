import '../../services/course_link.dart';
import 'notebook_archive.dart';
import '../../widgets/deer_art.dart';
import '../../widgets/study_cover.dart';
import '../../widgets/action_panel.dart';
import '../../widgets/entry_dialog.dart';
import 'dart:async';
import 'dart:convert';
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import '../../services/course_storage.dart';
import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/notebook_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/coach_tip.dart';

class NotebookPage extends StatefulWidget {
  const NotebookPage({super.key, this.course, this.courseRef = ''});
  final String courseRef;
  final String? course;

  @override
  State<NotebookPage> createState() => _NotebookPageState();
}

class _NotebookPageState extends State<NotebookPage> {
  final _search = TextEditingController();
  List<PocketNote>? _notes;
  bool _failed = false;
  String _query = '';
  bool _searching = false;
  String? _category;
  bool _alphabet = false;
  bool _pinnedOnly = false;

  bool _inCourse(PocketNote note) =>
      widget.course == null ||
      CourseLink(widget.course!, widget.courseRef)
          .matches(note.course, note.courseRef);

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
        if (!notes.any((n) => n.pinned && _inCourse(n))) _pinnedOnly = false;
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
    await openNotebookEditor(context,
        note: note,
        course: note == null ? widget.course : null,
        courseRef: note == null ? widget.courseRef : note.courseRef);
    if (mounted) {
      _clearSearch();
      final previous = _notes?.length ?? 0;
      if (await _update(NotebookStore.read()) &&
          mounted &&
          note == null &&
          (_notes?.length ?? 0) > previous) {
        setState(() {
          _pinnedOnly = false;
          _category = null;
        });
      }
    }
  }

  Future<void> _organize() async {
    final v = await pickAction(
        context,
        '整理笔记',
        [
          panelItem('草稿箱', Icons.drafts_outlined),
          panelItem('回收站', Icons.delete_outline),
          panelItem(_alphabet ? '按修改时间排序' : '按标题排序', Icons.sort_by_alpha,
              id: 'sort'),
          panelItem('备份与导入', Icons.folder_zip_outlined)
        ],
        groupAt: 2);
    if (v == null || !mounted) return;
    if (v == 'sort') {
      setState(() => _alphabet = !_alphabet);
      return;
    }
    if (v == '备份与导入') {
      await openNotebookData(context);
    } else {
      await Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => NotebookArchive(
                  drafts: v == '草稿箱',
                  edit: (c, n) => openNotebookEditor(c, note: n))));
    }
    if (mounted) _update(NotebookStore.read());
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
    final scoped = notes?.where(_inCourse).toList() ?? <PocketNote>[];
    final pins = scoped.where((n) => n.pinned).length;
    final categories = {
      for (final n in scoped)
        if (n.category.isNotEmpty) n.category
    };
    final active = categories.contains(_category) ? _category : null;
    final visible = scoped
        .where((n) => !_pinnedOnly || n.pinned)
        .where((n) => active == null || n.category == active)
        .where((note) =>
            note.category.toLowerCase().contains(_query) ||
            note.course.toLowerCase().contains(_query) ||
            note.heading.toLowerCase().contains(_query) ||
            note.body.toLowerCase().contains(_query))
        .toList();
    if (_alphabet) {
      visible.sort((a, b) => a.pinned == b.pinned
          ? a.heading.compareTo(b.heading)
          : a.pinned
              ? -1
              : 1);
    }
    return Stack(children: [
      StyledPageScaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text(widget.course ?? S.tr('记事本'),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
                onPressed: _organize,
                tooltip: '整理笔记',
                icon: const Icon(Icons.folder_open_rounded)),
            IconButton(
              tooltip: S.tr(_searching ? '关闭搜索' : '搜索记事'),
              icon:
                  Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
              onPressed: () {
                if (_searching) _clearSearch();
                setState(() {
                  _searching = !_searching;
                  _pinnedOnly = false;
                  _category = null;
                });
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
                    if (_searching)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                              S.trArgs('{n} 条记事 · 仅本机', {'n': visible.length}),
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
                                          DeerArt(_query.isEmpty
                                              ? EmptyArtVariant.note
                                              : EmptyArtVariant.search),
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
                                key: ValueKey(_searching),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 16, 100),
                                itemCount:
                                    visible.length + (_searching ? 0 : 1),
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  if (!_searching && index == 0) {
                                    return _overview(
                                        visible, categories, active, pins);
                                  }
                                  return _card(
                                      visible[_searching ? index : index - 1]);
                                },
                              )),
                  ])),
      ),
      if (notes != null)
        const FirstUseTip(
          id: 'notebook_page',
          title: '新建一页笔记',
          message: '写好后点完成。点右上方的文件夹可打开草稿箱和回收站，或备份笔记。',
          bottom: true,
          inset: 60,
        ),
    ]);
  }

  Widget _overview(List<PocketNote> visible, Set<String> categories,
      String? active, int pins) {
    Widget filter(String label, {String? category, bool pinned = false}) {
      final selected =
          pinned ? _pinnedOnly : !_pinnedOnly && category == active;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          showCheckmark: false,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          selected: selected,
          selectedColor: context.actionColor,
          backgroundColor: context.cardColor,
          side: BorderSide(
              color: selected ? context.actionColor : context.borderColor),
          avatar: pinned
              ? Icon(Icons.push_pin_rounded,
                  size: 16,
                  color: selected ? context.cardColor : context.warningColor)
              : null,
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSmall,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? context.cardColor : context.textSecondary,
                )),
          ),
          onSelected: (value) => setState(() {
            _category = value ? category : null;
            _pinnedOnly = value && pinned;
          }),
        ),
      );
    }

    final chips = [
      filter(S.tr('全部')),
      if (pins > 0) filter(S.trArgs('置顶 {n}', {'n': pins}), pinned: true),
      for (final name in categories) filter(name, category: name),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      StudyCover(
        variant: EmptyArtVariant.note,
        title: S.trArgs('{n} 篇笔记', {'n': visible.length}),
        detail: S.tr('仅保存在本机'),
      ),
      if (chips.length > 1) ...[
        const SizedBox(height: 8),
        if (chips.length <= 6)
          Wrap(children: chips)
        else
          SingleChildScrollView(
              scrollDirection: Axis.horizontal, child: Row(children: chips)),
      ],
    ]);
  }

  Widget _metadata(PocketNote note) {
    final color = Color.lerp(
        note.pinned ? context.warningColor : context.actionColor,
        context.textPrimary,
        .45)!;
    Widget tag(IconData icon, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 14),
            const SizedBox(width: 4),
            Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: color,
                        fontSize: AppTheme.fontCaption,
                        fontWeight: FontWeight.w600))),
          ],
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 12),
      child: Wrap(spacing: 12, runSpacing: 4, children: [
        if (note.category.isNotEmpty) tag(Icons.tag_rounded, note.category),
        if (note.course.isNotEmpty) tag(Icons.menu_book_rounded, note.course),
        if (note.image.isNotEmpty) tag(Icons.photo_outlined, S.tr('含图片')),
      ]),
    );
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
                    note.pinned ? context.warningColor : context.textTertiary,
                icon: Icon(
                    note.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 19),
                onPressed: () => _update(NotebookStore.togglePin(note))),
          ]),
          if (note.category.isNotEmpty ||
              note.course.isNotEmpty ||
              note.image.isNotEmpty)
            _metadata(note),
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
            IconButton(
                tooltip: S.tr('更多'),
                icon: Icon(Icons.more_horiz_rounded,
                    color: context.textSecondary),
                onPressed: () async {
                  final v = await pickAction(context, note.heading,
                      [panelItem(S.tr('删除'), Icons.delete_outline_rounded)]);
                  if (v != null && mounted) await _remove(note);
                }),
          ]),
        ]),
      ),
    );
  }
}

Future<void> openNotebookEditor(BuildContext context,
    {String? course, String? courseRef, PocketNote? note}) async {
  await Navigator.push<bool>(
      context,
      MaterialPageRoute(
          builder: (_) => _NoteEditor(
              note: note,
              course: course,
              courseRef: courseRef ?? note?.courseRef ?? '')));
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({this.note, this.course, required this.courseRef});
  final String courseRef;
  final PocketNote? note;
  final String? course;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> with WidgetsBindingObserver {
  final _undo = UndoHistoryController();
  final _bodyFocus = FocusNode();
  int _seq = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!_saving && _dirty && !_empty) {
        timer?.cancel();
        unawaited(_flush(_seq));
      }
    }
  }

  void _checklist() {
    final sel = _text.selection;
    final pos = sel.isValid ? sel.start : _text.text.length;
    final initial = pos == 0 ? 0 : _text.text.lastIndexOf('\n', pos - 1) + 1;
    final row = _text.text.substring(initial);
    final checked = row.startsWith('☑ '), blank = row.startsWith('☐ ');
    final value = _text.text.replaceRange(
        initial, initial + (checked || blank ? 2 : 0), blank ? '☑ ' : '☐ ');
    _text.value = TextEditingValue(
        text: value,
        selection:
            TextSelection.collapsed(offset: pos + (checked || blank ? 0 : 2)));
    _bodyFocus.requestFocus();
    _change();
  }

  late final _title = TextEditingController(text: widget.note?.heading);
  late final _text = TextEditingController(text: widget.note?.body);
  late final draftId = widget.note?.draft == true
      ? widget.note!.id
      : 'draft:${DateTime.now().microsecondsSinceEpoch}';
  late String category = widget.note?.category ?? '',
      course = widget.course ?? widget.note?.course ?? '',
      image = widget.note?.image ?? '';
  late String courseRef = widget.courseRef;
  Timer? timer;
  bool autosaved = false;
  void _change() {
    setState(() => autosaved = false);
    timer?.cancel();
    final seq = ++_seq;
    timer = Timer(const Duration(milliseconds: 600), () => _flush(seq));
  }

  Future<bool> _flush(int seq) async {
    try {
      if (_empty || !_dirty) {
        if (widget.note?.draft != true) await NotebookStore.purge(draftId);
        return true;
      }
      await NotebookStore.autosave(PocketNote(
          id: draftId,
          text: _text.text,
          title: _title.text,
          updated: DateTime.now(),
          category: category,
          course: course,
          courseRef: courseRef,
          image: image,
          draft: true));
      if (mounted && seq == _seq) {
        setState(() {
          autosaved = true;
          _failed = false;
        });
      }
      return true;
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _failed = true);
      return false;
    }
  }

  Future<void> _action(String action) async {
    try {
      if (action == '历史版本') {
        final rows = widget.note!.history;
        final pick = await showDialog<int>(
            context: context,
            builder: (ctx) => ActionPanel(
                title: '历史版本',
                caption: '最多保留 5 次短文本修改，选取后可编辑再保存',
                child: Column(children: [
                  for (final (i, v) in rows.indexed)
                    ExpansionTile(
                        title: Text(v.title.isEmpty ? '无标题' : v.title),
                        subtitle:
                            Text(v.at.replaceFirst('T', ' ').split('.').first),
                        children: [
                          SelectableText(v.body),
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, i),
                              child: const Text('载入到编辑器'))
                        ])
                ])));
        if (pick != null && mounted) {
          _title.text = rows[pick].title;
          _text.text = rows[pick].body;
          _change();
        }
        return;
      }
      if (action == '导出') {
        final md =
            '# ${_title.text}\n\n$category $course\n\n${_text.text}\n\n${image.isEmpty ? '' : '![附件](data:image/jpeg;base64,$image)'}';
        await Share.shareXFiles([
          XFile.fromData(utf8.encode(md),
              mimeType: 'text/markdown', name: 'note.md')
        ], fileNameOverrides: [
          'note.md'
        ]);
        return;
      }
      if (action == '插入图片') {
        final f = await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 1040,
            maxHeight: 1040,
            imageQuality: 76);
        if (f == null || !mounted) return;
        if (await f.length() > 450000) throw StateError('图片过大');
        image = base64Encode(await f.readAsBytes());
      } else if (action == '移除图片') {
        image = '';
      } else {
        final String? pick;
        if (action == '分类') {
          String value = category;
          pick = await showDialog<String>(
              context: context,
              builder: (ctx) => EntryDialog(
                      title: action,
                      action: '完成',
                      onSave: () => Navigator.pop(ctx, value.trim()),
                      children: [
                        TextFormField(
                            initialValue: value,
                            decoration: EntryDialog.field(ctx, '分类名称'),
                            onChanged: (v) => value = v,
                            maxLength: 24)
                      ]));
        } else {
          final table = await CourseStorage.activeTable();
          final options = {
            for (final c in table.courses)
              CourseLink.forLesson(table.id, c).key: c
          };
          if (!mounted) return;
          final choice = await pickAction(
              context,
              action,
              [
                panelItem('不关联', Icons.link_off, id: ''),
                for (final entry in options.entries)
                  panelItem(
                      [entry.value.name, entry.value.teacher]
                          .where((s) => s.trim().isNotEmpty)
                          .join(' · '),
                      Icons.school_outlined,
                      id: entry.key)
              ],
              selected:
                  courseRef.isEmpty && course.isNotEmpty ? null : courseRef,
              caption: table.name);
          if (choice == null || !mounted) return;
          courseRef = choice;
          course = options[choice]?.name ?? '';
          _change();
          return;
        }
        if (pick == null || !mounted) return;
        category = pick;
      }
      if (mounted) _change();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('操作失败，请检查分享权限或选择更小的图片')));
      }
    }
  }

  bool _saving = false;
  bool _discard = false;
  bool _failed = false;

  bool get _dirty =>
      widget.note?.draft == true ||
      category != (widget.note?.category ?? '') ||
      courseRef != (widget.note?.courseRef ?? '') ||
      course != (widget.note?.course ?? '') ||
      image != (widget.note?.image ?? '') ||
      _text.text.trim() != (widget.note?.body ?? '') ||
      _title.text.trim() != (widget.note?.heading ?? '');
  bool get _empty => _title.text.trim().isEmpty && _text.text.trim().isEmpty;

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _undo.dispose();
    _bodyFocus.dispose();
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_saving || _discard) return;
    if (_dirty) {
      _discard = true;
      final leave = await showDialog<int>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
                  backgroundColor: ctx.cardColor,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                      side: BorderSide(color: ctx.borderColor)),
                  title: Row(children: [
                    const Expanded(child: Text('离开编辑器？')),
                    IconButton(
                        tooltip: '关闭',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx, 0))
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, 1),
                        child: Text(S.tr('放弃更改'),
                            style: TextStyle(color: ctx.dangerColor))),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, 0),
                        child: Text(S.tr('继续编辑'))),
                    if (!_empty)
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, 2),
                          child: const Text('保留草稿'))
                  ]));
      _discard = false;
      if (!mounted || leave == null || leave == 0) return;
      timer?.cancel();
      setState(() => _saving = true);
      try {
        if (leave == 2) {
          if (!await _flush(++_seq)) {
            if (mounted) setState(() => _saving = false);
            return;
          }
        } else if (widget.note?.draft != true) {
          await NotebookStore.purge(draftId);
        } else {
          await NotebookStore.autosave(widget.note!);
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _saving = false;
            _failed = true;
          });
        }
        return;
      }
      if (!mounted) return;
    }
    Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_saving || _empty) return;
    setState(() => _saving = true);
    try {
      timer?.cancel();
      await NotebookStore.save(_text.text,
          title: _title.text,
          existing: widget.note?.draft == true ? null : widget.note,
          category: category,
          course: course,
          courseRef: courseRef,
          image: image,
          draftId: draftId);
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
              IconButton(
                  tooltip: '笔记工具',
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: () async {
                    final v = await pickAction(context, '笔记工具', [
                      if (widget.note?.history.isNotEmpty == true)
                        panelItem('历史版本', Icons.history),
                      panelItem('分类', Icons.sell_outlined),
                      panelItem('关联课程', Icons.school_outlined),
                      panelItem(image.isEmpty ? '插入图片' : '移除图片',
                          Icons.image_outlined),
                      panelItem('导出', Icons.ios_share_rounded)
                    ]);
                    if (v != null && mounted) await _action(v);
                  }),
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
                  onChanged: (_) => _change(),
                  style: TextStyle(
                      fontSize: AppTheme.fontHeading,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary),
                  decoration: InputDecoration(
                      hintText: S.tr('标题'), border: InputBorder.none),
                ),
                if (category.isNotEmpty ||
                    course.isNotEmpty ||
                    image.isNotEmpty)
                  Row(children: [
                    if (image.isNotEmpty)
                      InkWell(
                          onTap: () => showDialog<void>(
                              context: context,
                              builder: (_) => Dialog(
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                        const CloseButton(),
                                        Flexible(
                                            child: InteractiveViewer(
                                                child: noteImage(image)))
                                      ]))),
                          child: noteImage(image, width: 40, height: 36)),
                    Expanded(
                        child: Text(
                            [category, course]
                                .where((e) => e.isNotEmpty)
                                .join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis))
                  ]),
                Divider(height: 16, color: context.borderColor),
                Expanded(
                  child: TextField(
                    controller: _text,
                    focusNode: _bodyFocus,
                    undoController: _undo,
                    readOnly: _saving,
                    onChanged: (_) => _change(),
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
                ValueListenableBuilder<UndoHistoryValue>(
                    valueListenable: _undo,
                    builder: (_, state, child) => Row(children: [
                          IconButton(
                              tooltip: '清单项或切换完成',
                              onPressed: _saving ? null : _checklist,
                              icon: const Icon(Icons.checklist_rounded)),
                          IconButton(
                              tooltip: '撤销输入',
                              onPressed:
                                  !_saving && state.canUndo ? _undo.undo : null,
                              icon: const Icon(Icons.undo_rounded)),
                          IconButton(
                              tooltip: '重做输入',
                              onPressed:
                                  !_saving && state.canRedo ? _undo.redo : null,
                              icon: const Icon(Icons.redo_rounded)),
                          Expanded(
                              child: Text(
                                  '${_text.text.characters.length} 字 · ${autosaved ? '草稿已保存' : '仅本机'}',
                                  textAlign: TextAlign.end,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: AppTheme.fontSmall,
                                      color: context.textSecondary)))
                        ]))
              ]),
            ),
          ),
        ),
      );
}
