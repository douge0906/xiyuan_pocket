import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../services/app_locale.dart';
import '../services/chaoxing/chaoxing_sync_service.dart';
import '../theme/app_theme.dart';
import 'course_date_picker.dart';

String learningDay(DateTime day) => '${day.month}/${day.day}';

String learningRange(Todo todo) {
  final end = todo.lastLearningDay;
  final start = todo.date;
  final range = start.year == end.year
      ? '${learningDay(start)} – ${learningDay(end)}'
      : '${Todo.dayKeyOf(start)} – ${Todo.dayKeyOf(end)}';
  final expired = end.isBefore(DateUtils.dateOnly(DateTime.now()));
  final label = expired
      ? '提醒已结束'
      : todo.hasEstimatedEnd
          ? '暂定提醒'
          : '每日待办';
  return '${S.tr(label)}  $range';
}

Future<void> runLearningAction(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.tr('未能保存，请刷新后重试'))),
    );
  }
}

Widget _title(BuildContext context, String label) => Row(children: [
      Expanded(
          child: Text(S.tr(label),
              style: TextStyle(
                  fontSize: AppTheme.fontHeading,
                  color: context.textPrimary,
                  fontWeight: FontWeight.w600))),
      IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded),
          tooltip: S.tr('关闭')),
    ]);

RoundedRectangleBorder _shape(BuildContext context) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTheme.radiusLg),
    side: BorderSide(color: context.borderColor));

Future<void> confirmLearningRemoval(
    BuildContext context, String title, Future<void> Function() remove) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => AlertDialog(
      backgroundColor: dialog.cardColor,
      scrollable: true,
      shape: _shape(dialog),
      titlePadding: const EdgeInsets.fromLTRB(20, 12, 6, 0),
      title: _title(dialog, '永久移除'),
      content:
          Text('「$title」\n\n${S.tr("从本机列表及关联待办或考试中移除，以后同步不再导入。不影响学习通原始记录。")}'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog), child: Text(S.tr('取消'))),
        TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(S.tr('永久移除'),
                style: TextStyle(color: dialog.dangerColor))),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    await runLearningAction(context, remove);
  }
}

Future<void> editLearningRange(BuildContext context, Todo todo) async {
  final today = DateUtils.dateOnly(DateTime.now());
  final limit = todo.dueAt == null
      ? DateTime(today.year + 10, 12, 31)
      : DateUtils.dateOnly(todo.dueAt!);
  if (limit.isBefore(today)) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.tr('作业已截止'))));
    return;
  }
  var start = todo.date;
  var end = todo.lastLearningDay;
  var follow = todo.learningEnd == null && todo.dueAt != null;
  if (end.isBefore(today)) {
    start = today;
    end = todo.dueAt == null
        ? DateTime(today.year, today.month, today.day + 6)
        : limit;
    follow = todo.dueAt != null;
  }
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => StatefulBuilder(builder: (dialog, refresh) {
      Future<void> pick(bool first) async {
        final initial = first ? start : end;
        final choice = await showCourseDatePicker(
          context: dialog,
          helpText: S.tr(first ? '开始提醒' : '最后提醒日'),
          initialDate: initial.isBefore(today) ? today : initial,
          firstDate: first || start.isBefore(today) ? today : start,
          lastDate: limit,
        );
        if (choice == null || !dialog.mounted) return;
        refresh(() {
          if (first) {
            start = choice;
            if (end.isBefore(start)) end = start;
          } else {
            end = choice;
            follow = false;
          }
        });
      }

      return AlertDialog(
        backgroundColor: dialog.cardColor,
        shape: _shape(dialog),
        scrollable: true,
        titlePadding: const EdgeInsets.fromLTRB(20, 12, 6, 0),
        title: _title(dialog, '每日待办'),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(todo.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: AppTheme.fontBody, color: dialog.textPrimary)),
              const SizedBox(height: 8),
              Text(
                  S.tr(todo.dueAt == null
                      ? '平台未提供截止时间，默认提醒 7 天。可自行调整，不改变提交时间。'
                      : '起止日都提醒，完成后停止。不会修改学习通截止时间。'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: dialog.textSecondary)),
              for (final first in [true, false])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(S.tr(first ? '开始提醒' : '最后提醒日'),
                      style: const TextStyle(fontSize: AppTheme.fontBody)),
                  trailing: Text(Todo.dayKeyOf(first ? start : end),
                      style: TextStyle(
                          color: dialog.textSecondary,
                          fontSize: AppTheme.fontBody)),
                  onTap: () => pick(first),
                ),
              if (todo.dueAt != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(S.tr('跟随平台截止日'),
                      style: const TextStyle(fontSize: AppTheme.fontBody)),
                  value: follow,
                  onChanged: (value) => refresh(() {
                    follow = value == true;
                    if (follow) end = limit;
                  }),
                ),
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog), child: Text(S.tr('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(S.tr('保存'))),
        ],
      );
    }),
  );
  if (saved == true && context.mounted) {
    await runLearningAction(
        context,
        () =>
            LearningPlan.reschedule(todo, start, end, followDeadline: follow));
  }
}
