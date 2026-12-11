import 'package:flutter/material.dart';

import '../models/course_model.dart';
import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'course_background.dart';
import 'entry_dialog.dart';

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

  static const _names = {
    CourseColorScheme.soft: '清透蓝',
    CourseColorScheme.standard: '暖白纸面',
    CourseColorScheme.vivid: '紧凑青绿',
  };

  @override
  Widget build(BuildContext context) {
    final title = _names[_selected]!;
    final description = switch (_selected) {
      CourseColorScheme.soft => '现有默认外观，浅蓝底配无网格色块。',
      CourseColorScheme.standard => '暖色柔光、轻网格和圆角课程卡。',
      CourseColorScheme.vivid => '低行高与窄时间栏，优先显示课程和教室。',
    };
    return EntryDialog(
      title: S.tr('选择课表样式'),
      action: S.tr('应用此方案'),
      onSave: () => Navigator.of(context).pop(_selected),
      children: [
        Wrap(
          spacing: AppTheme.gapSm,
          children: [
            for (final scheme in CourseColorScheme.values)
              ChoiceChip(
                selected: _selected == scheme,
                label: Text(S.tr(scheme.label)),
                onSelected: (_) => setState(() => _selected = scheme),
              ),
          ],
        ),
        const SizedBox(height: AppTheme.gapMd),
        Text(S.tr(title), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppTheme.gapXs),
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
    const ink = Color(0xFF283547);
    final grid = settings['showGridLines'] == true
        ? TableBorder(
            horizontalInside: BorderSide(color: ink.withValues(alpha: .12)),
            verticalInside: BorderSide(color: ink.withValues(alpha: .12)),
          )
        : null;
    final timeWidth = (settings['timeColWidth'] as num).toDouble() * .74;
    final rowHeight = (settings['rowHeight'] as num).toDouble() * .78;
    Widget label(String text) => Center(
        child: Text(text, style: const TextStyle(color: ink, fontSize: 11)));

    return ClipRRect(
      borderRadius: AppTheme.radiusSmAll,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: CourseBackground.gradientFor(
              base,
              (settings['bgGradientStrength'] as num).toDouble(),
              settings['bgGradientStyle'] as String),
        ),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Table(
            columnWidths: {0: FixedColumnWidth(timeWidth)},
            border: grid,
            children: [
              TableRow(
                children: [
                  const SizedBox(height: 28),
                  for (final day in ['一', '二', '三', '四', '五'])
                    SizedBox(height: 28, child: label(S.tr(day))),
                ],
              ),
              for (var row = 0; row < 3; row++)
                TableRow(children: [
                  SizedBox(height: rowHeight, child: label('${row + 1}')),
                  for (var column = 0; column < 5; column++)
                    SizedBox(
                      height: rowHeight,
                      child: _cell(row, column, settings, ink),
                    ),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(int row, int column, Map<String, dynamic> settings, Color ink) {
    final course =
        _courses.where((c) => c.$1 == row && c.$2 == column).firstOrNull;
    if (course == null) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.all((settings['blockMargin'] as num).toDouble()),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      decoration: BoxDecoration(
        color: courseColorFor(course.$5, scheme),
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
                    color: ink, fontSize: 10, fontWeight: FontWeight.w600)),
            Text(course.$4, style: TextStyle(color: ink, fontSize: 9)),
          ],
        ),
      ),
    );
  }
}
