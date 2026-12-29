part of 'course_table_settings_page.dart';

extension _AiryCourseSettings on _CourseTableSettingsPageState {
  /// 课表时间、周数、自动更新等非外观行为仍走原有保存流程。
  void _stageVisuals(Iterable<String> keys) {
    if (!AppTheme.isAiry) return;
    final visual = keys
        .where((k) =>
            k == 'backgroundImage' || CourseStorage.appearanceKeys.contains(k))
        .toSet();
    if (visual.isEmpty) return;
    if (_beforePreview == null) {
      _beforePreview = Map.of(_display);
      _onlyThisTable = true;
      _draftKeys = {};
    }
    if (visual.contains('backgroundColor')) {
      visual.addAll({'gradientEnd', 'backgroundImage'});
    }
    if (visual.any(_CourseTableSettingsPageState._backgroundKeys.contains)) {
      _airyPreset = null;
    }
    _draftKeys?.addAll(visual);
  }

  void _liveBackground(Map<String, dynamic> next) {
    _stageVisuals(['backgroundColor']);
    _showDisplay(next);
  }

  void _selectAiry(AiryCoursePreset preset) {
    if (_applyingPreview || _airyPreset == preset) return;
    if (_beforePreview == null) _onlyThisTable = true;
    final before = _beforePreview ??= Map.of(_display);
    _activeSlider = null;
    _previewExpanded = true;
    _removeDraftImage();
    _airyPreset = preset;
    _useAiryBackground = false;
    final patch = preset.patch();
    _draftKeys = patch.keys.toSet();
    _showDisplay(CourseStorage.applyAppearance(before, patch));
  }

  void _toggleAiryBackground(bool enable) {
    final before = _beforePreview;
    if (before == null || _airyPreset != AiryCoursePreset.full) return;
    _useAiryBackground = enable;
    const keys = _CourseTableSettingsPageState._backgroundKeys;
    final next = Map<String, dynamic>.of(_display)
      ..removeWhere((k, _) => keys.contains(k));
    if (enable) {
      next.addAll(AiryCoursePreset.background);
      next['backgroundImage'] = '';
      _draftKeys!.addAll(keys);
    } else {
      next.addEntries(before.entries.where((e) => keys.contains(e.key)));
      _draftKeys!.removeAll(keys);
    }
    _showDisplay(next);
  }

  Widget _airyChoices() {
    final t = context.tokens;
    Widget option(AiryCoursePreset preset, String label) {
      final selected = _airyPreset == preset;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            key: ValueKey('airy-course-${preset.name}'),
            onPressed: () => _selectAiry(preset),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              minimumSize: const Size(0, 44),
              backgroundColor: selected ? t.ctaFill : t.accentWash,
              foregroundColor: selected ? t.ctaForeground : t.actionInk,
              shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusMdAll),
            ),
            child: Text(S.tr(label), textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: userCard(
        context,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.layers_outlined, size: 18, color: t.actionInk),
            const SizedBox(width: 6),
            Expanded(
                child: Text(S.tr('轻盈紫'),
                    style: TextStyle(
                        color: t.ink,
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 6),
          Text(
              S.tr(_airyPreset == AiryCoursePreset.full
                  ? '调整网格、配色和课程信息顺序，可保留原背景。'
                  : '先看效果，点应用才会保存。仅改卡片保留配色和背景。'),
              style: TextStyle(
                  color: t.inkSecondary,
                  height: 1.45,
                  fontSize: AppTheme.fontSmall)),
          const SizedBox(height: 10),
          Row(children: [
            option(AiryCoursePreset.cards, '仅改卡片'),
            const SizedBox(width: 10),
            option(AiryCoursePreset.full, '完整外观'),
          ]),
          if (_airyPreset == AiryCoursePreset.full)
            SwitchListTile(
              key: const ValueKey('airy-course-background'),
              value: _useAiryBackground,
              contentPadding: EdgeInsets.zero,
              dense: true,
              onChanged: _toggleAiryBackground,
              title: Text(S.tr('使用浅紫渐变背景')),
            ),
        ]),
      ),
    );
  }

  Widget _previewGrid(CourseDisplay values, double height,
          {bool wholeWeek = false}) =>
      CourseDisplayScope(
        display: values,
        child: CourseStylePreview(
          courses: _previewCourses,
          week: _previewWeek,
          monday: _previewMonday,
          todayWeekday: _previewToday,
          blocks: _previewBlocks,
          maxHeight: height,
          fullWeek: wholeWeek,
        ),
      );

  Future<void> _compareWeek() async {
    final original = _beforePreview;
    final before = original == null ? null : CourseDisplay.fromMap(original);
    final after = _values;
    var current = true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => Dialog(
          backgroundColor: ctx.surfaceColor,
          insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          shape: RoundedRectangleBorder(
              borderRadius: AppTheme.radiusLgAll,
              side: BorderSide(color: ctx.borderColor)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600, maxHeight: 930),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
              child: Column(children: [
                Row(children: [
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        _previewCourses.isEmpty
                            ? S.tr('整周预览 · 示例课程')
                            : '$_tableName · ${S.trArgs('第{n}周', {
                                    'n': _previewWeek
                                  })}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: AppTheme.fontTitle,
                            color: ctx.textPrimary,
                            fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                      tooltip: S.tr('关闭'),
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded)),
                ]),
                if (before != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      for (final selected in [false, true])
                        Expanded(
                            child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Semantics(
                            selected: current == selected,
                            child: TextButton(
                              onPressed: () =>
                                  refresh(() => current = selected),
                              style: TextButton.styleFrom(
                                backgroundColor: current == selected
                                    ? ctx.tokens.accentWash
                                    : null,
                                foregroundColor: current == selected
                                    ? ctx.actionColor
                                    : ctx.textSecondary,
                                minimumSize: const Size(0, 42),
                              ),
                              child: Text(S.tr(selected ? '调整后' : '调整前')),
                            ),
                          ),
                        )),
                    ]),
                  ),
                Expanded(
                  child: LayoutBuilder(builder: (_, constraints) {
                    final width = constraints.maxWidth;
                    final logical = width.clamp(360.0, double.infinity);
                    final height = (constraints.maxHeight * logical / width)
                        .clamp(480.0, double.infinity);
                    return SingleChildScrollView(
                      child: SizedBox(
                        height: height * width / logical,
                        width: width,
                        child: FittedBox(
                          alignment: Alignment.topCenter,
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: logical,
                            child: _previewGrid(
                              current || before == null ? after : before,
                              height,
                              wholeWeek: true,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
