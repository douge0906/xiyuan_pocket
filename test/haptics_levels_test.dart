import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/haptics.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/ui_prefs.dart';
import 'package:xiyuan_pocket/widgets/tap_haptics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('xiyuan/haptics');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    UiPrefs.setHapticLevel(2);
    Haptics.fire(0);
  });

  test('原四档按语义迁移且新中档不会被再次升级为强', () async {
    for (final entry in [0, 1, 3, 4].asMap().entries) {
      SharedPreferences.setMockInitialValues({'ui_haptic_level': entry.key});
      expect(await StorageService.loadUiHapticLevel(), entry.value);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('ui_haptic_level_v2'), entry.value);
      await StorageService.saveUiHapticLevel(2);
      expect(await StorageService.loadUiHapticLevel(), 2);
    }
  });

  test('旧关闭偏好、未设置及新五档都能正确读取', () async {
    SharedPreferences.setMockInitialValues({'ui_haptics': false});
    expect(await StorageService.loadUiHapticLevel(), 0);
    SharedPreferences.setMockInitialValues({});
    expect(await StorageService.loadUiHapticLevel(), 2);
    for (var level = -1; level <= 5; level++) {
      await StorageService.saveUiHapticLevel(level);
      expect(await StorageService.loadUiHapticLevel(), level.clamp(0, 4));
    }
  });

  test('明确支持调幅才显示五档，无马达和通道错误分开处理', () async {
    for (final capability in HapticCapability.values) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'capability');
        return capability.name;
      });
      expect(await Haptics.capability(), capability);
    }
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'probe_failed');
    });
    expect(await Haptics.capability(), HapticCapability.binary);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await Haptics.capability(), HapticCapability.binary);
  });

  testWidgets('全局监听只试震一次新档位，选关闭和滑动都不震', (tester) async {
    final levels = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capability') return 'graded';
      if (call.method == 'tap') levels.add(call.arguments['level'] as int);
      return true;
    });
    await Haptics.capability();
    var next = 4;
    await tester.pumpWidget(TapHapticsScope(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          UiPrefs.setHapticLevel(next);
          Haptics.fire(next);
        },
        child: const SizedBox.expand(),
      ),
    ));
    final target = find.byType(GestureDetector);
    await tester.drag(target, const Offset(0, 80));
    await tester.pump();
    expect(levels, isEmpty);
    for (next in [4, 0, 1, 2, 3]) {
      await tester.tap(target);
      await tester.pump();
    }
    expect(levels, [4, 1, 2, 3]);
  });
}
