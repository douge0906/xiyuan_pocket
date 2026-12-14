import 'package:flutter/material.dart';

import '../models/course_model.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'course_background.dart';
import 'entry_dialog.dart';

class CourseSchemeChoices extends StatelessWidget {
  const CourseSchemeChoices({
    super.key,
    required this.selected,
    required this.onSelected,
    this.showNumbers = false,
  });

  final CourseColorScheme? selected;
  final ValueChanged<CourseColorScheme> onSelected;
  final bool showNumbers;

  static const _choices = [
    (CourseColorScheme.soft, '日常', '清透蓝'),
    (CourseColorScheme.standard, '易读', '暖白纸面'),
    (CourseColorScheme.vivid, 'wakeup', 'wakeup'),
  ];

  static String nameOf(CourseColorScheme scheme) =>
      _choices.firstWhere((choice) => choice.$1 == scheme).$3;

  static CourseColorScheme? matching(Map<String, dynamic> display) {
    final appearance = CourseStorage.localAppearanceOf(display);
    return CourseColorScheme.values.where((scheme) {
      final preset = CourseStorage.builtInAppearance(scheme);
      return preset.entries.every((entry) {
        final actual = appearance[entry.key];
        if (entry.key == 'cardFieldOrder') {
          return CourseStorage.cardFieldOrder(actual).join(',') ==
              CourseStorage.cardFieldOrder(entry.value).join(',');
        }
        final expected = entry.value;
        if (actual is num && expected is num) {
          return (actual - expected).abs() < 1e-6;
        }
        return actual == expected;
      });
    }).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (scheme, title, name) in _choices)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: scheme == CourseColorScheme.vivid ? 0 : AppTheme.gapSm,
              ),
              child: _card(
                  context, scheme, showNumbers ? scheme.label : title, name),
            ),
          ),
      ],
    );
  }

  Widget _card(BuildContext context, CourseColorScheme scheme, String title,
      String name) {
    final isSelected = scheme == selected;
    final appearance = CourseStorage.builtInAppearance(scheme);
    final accent = context.actionColor;
    final ink = isSelected ? accent : context.textSecondary;
    final radius = AppTheme.radiusMdAll;
    final colors = [0xFFD2E5F8, 0xFFF8D2D7, 0xFFD2F0E5];
    return Semantics(
      button: true,
      selected: isSelected,
      child: Tooltip(
        message: S.tr(name),
        child: Material(
          color: isSelected
              ? Color.alphaBlend(
                  accent.withValues(alpha: .08), context.surfaceColor)
              : context.surfaceColor,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: isSelected ? accent : context.borderColor),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: () => onSelected(scheme),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.gapSm, vertical: AppTheme.gapSm),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: AppTheme.radiusSmAll,
                    child: CourseColorCanvas(
                      color: Color(appearance['backgroundColor'] as int),
                      endColor: appearance['gradientEnd'] is int
                          ? Color(appearance['gradientEnd'] as int)
                          : null,
                      strength:
                          (appearance['bgGradientStrength'] as num).toDouble(),
                      style: appearance['bgGradientStyle'] as String,
                      child: Container(
                        height: 27,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < colors.length; i++)
                              Expanded(
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 1),
                                  height: i == 1 ? 10 : 19,
                                  decoration: BoxDecoration(
                                    color: courseColorFor(colors[i], scheme,
                                        chalk:
                                            appearance['chalkCards'] == true),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(S.tr(title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: ink,
                              fontSize: AppTheme.fontSmall,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w400))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CourseSchemePicker extends StatefulWidget {
  const CourseSchemePicker({super.key, required this.initial});

  final CourseColorScheme initial;

  static Future<CourseColorScheme?> show(
    BuildContext context, {
    required CourseColorScheme initial,
  }) =>
      showDialog<CourseColorScheme>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CourseSchemePicker(initial: initial),
      );

  @override
  State<CourseSchemePicker> createState() => _CourseSchemePickerState();
}

class _CourseSchemePickerState extends State<CourseSchemePicker> {
  late CourseColorScheme _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final title = CourseSchemeChoices.nameOf(_selected);
    final description = switch (_selected) {
      CourseColorScheme.soft => '晴空渐变从冰蓝过渡到湖蓝，搭配无网格课程卡。',
      CourseColorScheme.standard => '暖色柔光、轻网格和圆角课程卡。',
      CourseColorScheme.vivid => '雾蓝双色渐变、彩色白字卡和简洁表头，今天排在最后。',
    };
    return EntryDialog(
      title: S.tr('选择课表样式'),
      action: S.tr('应用此方案'),
      onSave: () => Navigator.of(context).pop(_selected),
      children: [
        CourseSchemeChoices(
          selected: _selected,
          onSelected: (scheme) => setState(() => _selected = scheme),
          showNumbers: true,
        ),
        const SizedBox(height: AppTheme.gapMd),
        if (title != _selected.label) ...[
          Text(S.tr(title), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTheme.gapXs),
        ],
        Text(S.tr(description), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: AppTheme.gapMd),
        _SchemeExample(scheme: _selected),
      ],
    );
  }
}

class _SchemeExample extends StatelessWidget {
  const _SchemeExample({required this.scheme});

  final CourseColorScheme scheme;

  static const _courses = <(int, int, String, String, int)>[
    (0, 0, '高数', 'A101', 0xFFD2E5F8),
    (0, 2, '英语', 'B202', 0xFFF8D2D7),
    (0, 4, '物理', 'A302', 0xFFE5D2F8),
    (1, 1, '程序设计', '机房 2', 0xFFD2F0E5),
    (1, 3, '工程制图', 'C203', 0xFFF8E5D2),
    (2, 0, '体育', '操场', 0xFFD2F0E5),
    (2, 2, '物理', 'A302', 0xFFE5D2F8),
    (2, 4, '高数', 'A101', 0xFFD2E5F8),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = CourseStorage.builtInAppearance(scheme);
    final base = Color(settings['backgroundColor'] as int);
    final ink =
        CourseBackground.inkFor(CourseBackground.displayColor(context, base));
    final grid = settings['showGridLines'] == true
        ? TableBorder(
            horizontalInside: BorderSide(color: ink.withValues(alpha: .12)),
            verticalInside: BorderSide(color: ink.withValues(alpha: .12)),
          )
        : null;
    final timeWidth = (settings['timeColWidth'] as num).toDouble() * .74;
    final rowHeight = (settings['rowHeight'] as num).toDouble() * .78;
    final dateHeight = (settings['dateRowHeight'] as num).toDouble() * .74;
    Widget label(String text) =>
        Center(child: Text(text, style: TextStyle(color: ink, fontSize: 11)));

    return ClipRRect(
      borderRadius: AppTheme.radiusSmAll,
      child: CourseColorCanvas(
        color: base,
        endColor: settings['gradientEnd'] is int
            ? Color(settings['gradientEnd'] as int)
            : null,
        strength: (settings['bgGradientStrength'] as num).toDouble(),
        style: settings['bgGradientStyle'] as String,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Table(
            columnWidths: {0: FixedColumnWidth(timeWidth)},
            border: grid,
            children: [
              TableRow(
                children: [
                  SizedBox(height: dateHeight),
                  for (final day in ['一', '二', '三', '四', '五'])
                    SizedBox(height: dateHeight, child: label(S.tr(day))),
                ],
              ),
              for (var row = 0; row < 3; row++)
                TableRow(children: [
                  SizedBox(height: rowHeight, child: label('${row + 1}')),
                  for (var column = 0; column < 5; column++)
                    SizedBox(
                      height: rowHeight,
                      child: _cell(row, column, settings),
                    ),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(int row, int column, Map<String, dynamic> settings) {
    final course =
        _courses.where((c) => c.$1 == row && c.$2 == column).firstOrNull;
    if (course == null) return const SizedBox.shrink();
    final chalk = settings['chalkCards'] == true;
    final fill = courseColorFor(course.$5, scheme, chalk: chalk);
    final ink = chalk ? Colors.white : CourseBackground.inkFor(fill);
    final fontScale = (settings['cardFontScale'] as num).toDouble();
    return Container(
      margin: EdgeInsets.all((settings['blockMargin'] as num).toDouble()),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      decoration: BoxDecoration(
        color: fill,
        borderRadius:
            BorderRadius.circular((settings['blockRadius'] as num).toDouble()),
        border: Border.all(
          color: ink.withValues(alpha: .16),
          width: (settings['blockBorderWidth'] as num).toDouble(),
          style: settings['blockBorderWidth'] == 0
              ? BorderStyle.none
              : BorderStyle.solid,
        ),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(S.tr(course.$3),
                style: TextStyle(
                    color: ink,
                    fontSize: 10 * fontScale,
                    fontWeight: FontWeight.w600)),
            Text(course.$4,
                style: TextStyle(color: ink, fontSize: 9 * fontScale)),
          ],
        ),
      ),
    );
  }
}
