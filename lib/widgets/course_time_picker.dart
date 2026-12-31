import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import 'wheel_picker_dialog.dart';

/// 考试编辑和待办提醒共用的 24 小时时间选择器。
Future<TimeOfDay?> showCourseTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? helpText,
}) {
  return showDialog<TimeOfDay?>(
    context: context,
    builder: (_) => _CourseTimePickerDialog(
      initialTime: initialTime,
      helpText: helpText,
    ),
  );
}

class _CourseTimePickerDialog extends StatefulWidget {
  final TimeOfDay initialTime;
  final String? helpText;

  const _CourseTimePickerDialog({
    required this.initialTime,
    this.helpText,
  });

  @override
  State<_CourseTimePickerDialog> createState() =>
      _CourseTimePickerDialogState();
}

class _CourseTimePickerDialogState extends State<_CourseTimePickerDialog> {
  late int _hour;
  late int _minute;
  late FixedExtentScrollController _hourCtrl;
  late FixedExtentScrollController _minuteCtrl;

  @override
  void initState() {
    super.initState();
    _hour = widget.initialTime.hour.clamp(0, 23);
    _minute = widget.initialTime.minute.clamp(0, 59);
    _hourCtrl = FixedExtentScrollController(initialItem: _hour);
    _minuteCtrl = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WheelPickerDialog(
      title: widget.helpText ?? '选择时间',
      onConfirm: () =>
          Navigator.of(context).pop(TimeOfDay(hour: _hour, minute: _minute)),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _wheel(_hourCtrl, 24, S.tr('小时'), (v) => _hour = v),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(':',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: WheelPickerDialog.ink))),
        _wheel(_minuteCtrl, 60, S.tr('分钟'), (v) => _minute = v),
      ]));

  Widget _wheel(FixedExtentScrollController controller, int count, String label,
          ValueChanged<int> onPick) =>
      Flexible(
          child: SizedBox(
              width: 76,
              child: Semantics(
                  label: label,
                  child: PickerWheel(
                      labels: List.generate(
                          count, (i) => i.toString().padLeft(2, '0')),
                      controller: controller,
                      onSelected: onPick))));
}
