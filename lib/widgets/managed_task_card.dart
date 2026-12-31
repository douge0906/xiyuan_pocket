import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'app_card.dart';

/// 复选框只用于多选。完成、恢复、改期可滑动，也可从更多操作进入。
class ManagedTaskCard extends StatelessWidget {
  const ManagedTaskCard(
      {super.key,
      required this.task,
      required this.now,
      required this.selected,
      required this.selecting,
      required this.overdue,
      required this.onSelect,
      required this.onEdit,
      required this.onMore,
      required this.onTomorrow,
      required this.onComplete});
  final Todo task;
  final DateTime now;
  final bool selected, selecting, overdue;
  final VoidCallback onSelect, onEdit;
  final Future<void> Function() onComplete, onMore, onTomorrow;

  String _date() {
    final day = task.date;
    final label = DateUtils.isSameDay(day, now)
        ? S.tr('今天')
        : DateUtils.isSameDay(day, DateUtils.addDaysToDate(now, 1))
            ? S.tr('明天')
            : DateUtils.isSameDay(day, DateUtils.addDaysToDate(now, -1))
                ? S.tr('昨天')
                : day.year == now.year
                    ? S.trArgs('{m}月{d}日', {'m': day.month, 'd': day.day})
                    : task.dayKey;
    final due = task.dueAt;
    if (due == null) return label;
    return '$label ${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.actionColor;
    final stack = MediaQuery.sizeOf(context).width < 364 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final tools = Flex(
        direction: stack ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
              tooltip: S.tr('推迟到明天'),
              onPressed: onTomorrow,
              icon: Icon(Icons.next_plan_outlined,
                  color: context.textSecondary, size: 21)),
          IconButton(
              tooltip: S.tr('待办操作'),
              onPressed: onMore,
              icon: Icon(Icons.more_horiz_rounded,
                  color: context.textSecondary, size: 21))
        ]);
    final row = Row(children: [
      Checkbox(
          value: selected,
          semanticLabel: S.trArgs('选择「{name}」', {'name': task.title}),
          onChanged: (_) => onSelect,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
      Expanded(child: _details(context)),
      if (!selecting) tools else const SizedBox(width: 12),
    ]);
    return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Dismissible(
            key: ValueKey(task.compositeKey),
            direction:
                selecting ? DismissDirection.none : DismissDirection.horizontal,
            background: Align(
                alignment: Alignment.centerLeft,
                child: Icon(
                    task.completed ? Icons.undo_rounded : Icons.done_rounded,
                    color: accent)),
            secondaryBackground: Align(
                alignment: Alignment.centerRight,
                child: Icon(Icons.more_horiz, color: accent)),
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                await onComplete();
              } else {
                await onMore();
              }
              return false;
            },
            child: AppCard(
                radius: AppTheme.radiusLg,
                clipBehavior: Clip.antiAlias,
                child: Material(
                    color: selected
                        ? accent.withValues(alpha: .09)
                        : Colors.transparent,
                    child: InkWell(
                        onTap: selecting ? onSelect : onEdit,
                        onLongPress: selecting ? null : onMore,
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
                            child: row))))));
  }

  Widget _details(BuildContext context) {
    final complete = task.completed;
    final dateInk = overdue ? context.dangerColor : context.textSecondary;
    final accent = context.actionColor;
    final small = TextStyle(
        color: context.textSecondary,
        fontSize: AppTheme.fontSmall,
        height: 1.45);
    final detail = [task.category, task.tag, task.linkedCourse]
        .where((e) => e.isNotEmpty)
        .toSet()
        .join(' · ');
    final steps = task.steps.length;
    final done = task.checked.where((i) => i >= 0 && i < steps).toSet().length;
    final status = complete
        ? S.tr('已归档')
        : overdue
            ? S.tr('逾期')
            : null;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(task.title,
              style: TextStyle(
                  fontSize: AppTheme.fontTitle,
                  fontWeight: FontWeight.w600,
                  color: complete ? context.textSecondary : context.textPrimary,
                  height: 1.4)),
          const SizedBox(height: 4),
          Wrap(
              spacing: 8,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text([if (status != null) status, _date()].join(' · '),
                    style: small.copyWith(
                        color: dateInk,
                        fontWeight:
                            overdue ? FontWeight.w600 : FontWeight.w500)),
                if (!complete && task.priority > 0)
                  Text(S.tr(task.priority == 1 ? '重要' : '紧急'),
                      style: small.copyWith(
                          fontWeight: FontWeight.w600,
                          color: task.priority == 1
                              ? accent
                              : context.dangerColor)),
                if (detail.isNotEmpty) Text(detail, style: small),
              ]),
          if (steps > 0) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                  child: ExcludeSemantics(
                      child: LinearProgressIndicator(
                          value: done / steps,
                          color: accent,
                          backgroundColor: accent.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(8)))),
              const SizedBox(width: 8),
              Text('$done/$steps',
                  style: small,
                  semanticsLabel: S.trArgs(
                      '子任务进度 {done}/{all}', {'done': done, 'all': steps})),
            ])
          ]
        ]));
  }
}
