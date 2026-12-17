import 'package:flutter/foundation.dart';
import '../repositories/todo_repository.dart';
import 'course_reminder_service.dart';

/// 两类提醒分开补排，任一失败都不应阻止另一类。后台不申请权限。
Future<bool> rescheduleReminders() async {
  var success = true;
  try {
    final result = await TodoRepository.instance.rescheduleAll();
    success = result.failed == 0;
  } catch (e) {
    success = false;
    debugPrint('[Boot] 待办补排失败 ${e.runtimeType}');
  }
  try {
    await CourseReminderService.rescheduleAll();
  } catch (e) {
    success = false;
    debugPrint('[Boot] 课程补排失败 ${e.runtimeType}');
  }
  return success;
}
