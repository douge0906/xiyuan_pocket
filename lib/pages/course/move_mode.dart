import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/action_panel.dart';

enum MoveMode { visual, form }

Future<MoveMode?> chooseMoveMode(BuildContext context,
    {bool settings = false}) async {
  const key = 'course_move_mode_v1';
  final prefs = await SharedPreferences.getInstance();
  final current =
      MoveMode.values.where((v) => v.name == prefs.getString(key)).firstOrNull;
  if (!settings && current != null) return current;
  if (!context.mounted) return null;
  final choice = await pickAction(
      context,
      '调课方式',
      [
        panelItem('可视化调课', Icons.touch_app_outlined, id: 'visual'),
        panelItem('表单调课', Icons.edit_calendar_outlined, id: 'form'),
      ],
      selected: current?.name,
      caption: '可视化调课可点选新位置，保留原课时。表单可修改教室和节次。选择后会记住，可在课表设置的「布局」中更改。');
  if (choice == null) return null;
  await prefs.setString(key, choice);
  return MoveMode.values.byName(choice);
}
