part of '../course_table_home_page.dart';

/// 课表冲突解决弹窗模块（从 `course_table_home_page.dart` 增量拆出，保持行为与样式不变）。
extension _CourseConflictDialog on _CourseTableHomePageState {
  /// 冲突解决弹窗（v1.6.0 重做）—— 两类冲突统一处理：
  /// 每组（一个冲突时段）列出涉及的多门课程，用户**逐组选择保留哪一门**
  /// （默认都保留；必须显式选中才会删）。被删掉的教务课记入忽略名单。
  Future<void> _resolveConflicts(List<List<Course>> groups,
      {int? forWeek}) async {
    final activeWeek = forWeek ?? _selectedWeek;
    if (groups.isEmpty || !mounted) return;
    final activeId = await CourseStorage.activeTableId();
    if (!mounted) return;

    final picked = List<int?>.filled(groups.length, null);
    bool? ok;
    _conflictOpen = true;
    try {
      ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
          final uniqueIds = <String>{};
          var pendingDelete = 0;
          for (int g = 0; g < groups.length; g++) {
            uniqueIds.addAll(groups[g].map((c) => c.id));
            final keep = picked[g];
            if (keep != null) pendingDelete += groups[g].length - 1;
          }
          final weekFirstGroups = groups
              .where((grp) =>
                  grp.where((c) => c.isActiveOnWeek(activeWeek)).length == 1)
              .length;
          return AlertDialog(
            backgroundColor: context.cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: BorderSide(color: AppTheme.cardStrokeColor(context.isDark)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            title: Row(
              children: [
                Icon(Icons.call_split_rounded,
                    size: 20, color: context.actionColor),
                const SizedBox(width: 8),
                Text(S.tr('时间冲突'),
                    style: const TextStyle(
                        fontSize: AppTheme.fontTitle,
                        fontWeight: FontWeight.bold)),
                const Spacer(),
                if (groups.length > 1)
                  Text(S.trArgs('{n} 处', {'n': groups.length}),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textTertiary)),
              ],
            ),
            content: SizedBox(
              width:
                  (MediaQuery.of(context).size.width - 96).clamp(280.0, 420.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(S.tr('同一时段有多门课。点一门＝保留它并移除其余，什么都不点＝全部保留。'),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            height: 1.5,
                            color: context.textTertiary)),
                    const SizedBox(height: 10),
                    Text(
                        S.trArgs('{g} 组冲突 · 共 {u} 门课程{del}', {
                          'g': groups.length,
                          'u': uniqueIds.length,
                          'del': pendingDelete > 0
                              ? S.trArgs(' · 将删除 {n} 门', {'n': pendingDelete})
                              : '',
                        }),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            fontWeight: FontWeight.w600,
                            color: context.textSecondary)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      _conflictQuickAction(
                        icon: Icons.done_all_rounded,
                        label: S.tr('全部保留'),
                        onTap: () => setModal(() {
                          for (int g = 0; g < groups.length; g++) {
                            picked[g] = null;
                          }
                        }),
                      ),
                      _conflictQuickAction(
                        icon: Icons.event_available_rounded,
                        label: weekFirstGroups > 0
                            ? S.trArgs('本周优先（{n} 组）', {'n': weekFirstGroups})
                            : S.tr('本周优先'),
                        onTap: weekFirstGroups == 0
                            ? null
                            : () => setModal(() {
                                  for (int g = 0; g < groups.length; g++) {
                                    final active = <int>[
                                      for (int i = 0; i < groups[g].length; i++)
                                        if (groups[g][i]
                                            .isActiveOnWeek(activeWeek))
                                          i,
                                    ];
                                    if (active.length == 1) {
                                      picked[g] = active.first;
                                    }
                                  }
                                }),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    for (int g = 0; g < groups.length; g++) ...[
                      if (g > 0) const Divider(height: 26),
                      _conflictGroup(g, groups[g], picked[g], activeWeek,
                          (v) => setModal(() => picked[g] = v)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: Text(S.tr('取消'),
                    style: TextStyle(color: context.textSecondary)),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, 40),
                ),
                child: Text(pendingDelete > 0
                    ? S.trArgs('确定 · 删除 {n} 门', {'n': pendingDelete})
                    : S.tr('确定')),
              ),
            ],
          );
        }),
      );
    } finally {
      _conflictOpen = false;
    }
    if (!mounted) return;
    await _ackConflicts(groups);
    if (ok != true) {
      _toast(S.tr('已保留本次冲突的课程'));
      return;
    }
    final toDelete = <Course>[];
    final dropped = <String>[];
    for (int g = 0; g < groups.length; g++) {
      final keep = picked[g];
      if (keep == null) continue;
      final group = groups[g];
      for (int i = 0; i < group.length; i++) {
        if (i == keep) continue;
        toDelete.add(group[i]);
        if (group[i].source == CourseSource.server) {
          dropped.add(CourseStorage.courseConflictKey(group[i]));
        }
      }
    }
    if (toDelete.isEmpty) {
      _toast(S.tr('已保留本次冲突的课程'));
      return;
    }
    await ref
        .read(courseProvider.notifier)
        .removeManyFrom(activeId, toDelete.map((c) => c.id));
    if (dropped.isNotEmpty) {
      final keys = await StorageService.loadDroppedCourseKeys();
      await StorageService.saveDroppedCourseKeys(<String>[...keys, ...dropped]);
    }
    if (!mounted) return;
    _toast(S.trArgs('已删除 {n} 门冲突课程', {'n': toDelete.length}));
  }

  /// 记下「这些冲突组用户已经处理过」→ 进课表页不再自动重复提醒。
  Future<void> _ackConflicts(List<List<Course>> groups) async {
    final saved = await StorageService.loadAcknowledgedConflicts();
    final merged = <String>{
      ...saved,
      ...groups.map(CourseStorage.conflictGroupKey),
    }.toList();
    await StorageService.saveAcknowledgedConflicts(merged);
  }

  Widget _conflictOption({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final primary = context.actionColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              color: selected
                  ? primary.withValues(alpha: 0.08)
                  : context.subtleFill,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(
                color: selected ? primary : context.borderColor,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _sourceTag(CourseSource source) {
    final isServer = source == CourseSource.server;
    final color = isServer
        ? context.actionColor
        : (source == CourseSource.imported
            ? const Color(0xFF8B5CF6)
            : context.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        switch (source) {
          CourseSource.server => S.tr('教务'),
          CourseSource.imported => S.tr('导入'),
          CourseSource.manual => S.tr('手动'),
        },
        style: TextStyle(
            fontSize: AppTheme.fontCaption, height: 1.1, color: color),
      ),
    );
  }

  Widget _weekTag() {
    final color = context.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        S.tr('非本周'),
        style: TextStyle(
            fontSize: AppTheme.fontCaption, height: 1.1, color: color),
      ),
    );
  }

  Widget _conflictQuickAction({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: AppTheme.fontSmall),
        foregroundColor: context.actionColor,
        side: BorderSide(color: context.borderColor),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
      ),
    );
  }

  Widget _conflictGroup(int index, List<Course> group, int? keep,
      int activeWeek, ValueChanged<int?> onPick) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(S.trArgs('第 {i} 组 · {n} 门课', {'i': index + 1, 'n': group.length}),
            style: TextStyle(
                fontSize: AppTheme.fontSmall,
                fontWeight: FontWeight.w600,
                color: context.textSecondary)),
        const SizedBox(height: 6),
        for (int i = 0; i < group.length; i++)
          _conflictOption(
            selected: keep == i,
            onTap: () => onPick(keep == i ? null : i),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 3,
                  height: 18.0 +
                      (group[i].endSlot - group[i].startSlot + 1)
                              .clamp(1, 6)
                              .toDouble() *
                          6.0,
                  decoration: BoxDecoration(
                    color: courseColorFor(
                        group[i].colorValue, CourseStorage.schemeCache,
                        chalk: CourseStorage.chalkCardsCache),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        group[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight:
                              keep == i ? FontWeight.w600 : FontWeight.w400,
                          color: keep == i
                              ? context.actionColor
                              : context.textPrimary,
                        ),
                      ),
                      if (group[i].className.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            group[i].className,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppTheme.fontCaption,
                                color: context.textTertiary),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          _slotLabel(group[i]),
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              fontWeight: FontWeight.w500,
                              color: keep == i
                                  ? context.actionColor
                                  : context.textSecondary),
                        ),
                      ),
                      if (group[i].teacher.isNotEmpty ||
                          group[i].classroom.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          [group[i].teacher, group[i].classroom]
                              .where((s) => s.isNotEmpty)
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption,
                              color: context.textTertiary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!group[i].isActiveOnWeek(activeWeek)) ...[
                  _weekTag(),
                  const SizedBox(width: 6),
                ],
                _sourceTag(group[i].source),
                if (keep == i) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.check_circle_rounded,
                      size: 18, color: context.actionColor),
                ],
              ],
            ),
          ),
        _conflictOption(
          selected: keep == null,
          onTap: () => onPick(null),
          child: Row(
            children: [
              Icon(
                Icons.done_all_rounded,
                size: 16,
                color:
                    keep == null ? context.actionColor : context.textTertiary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  S.tr('都保留'),
                  style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: keep == null
                        ? context.actionColor
                        : context.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
