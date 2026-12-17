import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/main.dart' as app;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('系统补排入口可重复执行，完成后回执且不申请通知权限', () async {
    SharedPreferences.setMockInitialValues({
      'todo_list': '[]',
      'course_reminder_enabled': false,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const boot = MethodChannel('pocket/reminder_boot');
    const notifications =
        MethodChannel('dexterous.com/flutter/local_notifications');
    final completed = <bool>[];
    final calls = <String>[];
    messenger.setMockMethodCallHandler(boot, (call) async {
      expect(call.method, 'finished');
      completed.add(call.arguments as bool);
      return null;
    });
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(boot, null);
      messenger.setMockMethodCallHandler(notifications, null);
    });

    await app.notificationRescheduleEntrypoint();
    await app.notificationRescheduleEntrypoint();
    expect(completed, [true, true]);
    expect(calls.where((m) => m.toLowerCase().contains('request')), isEmpty);
  });
}
