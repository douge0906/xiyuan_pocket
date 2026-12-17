import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/widgets/widget_opacity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final store = <String, Object?>{};

  setUp(() {
    store.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'),
            (call) async {
      switch (call.method) {
        case 'saveWidgetData':
          store['${call.arguments['id']}'] = call.arguments['data'];
          return true;
        case 'getWidgetData':
          return store['${call.arguments['id']}'];
        default:
          return null;
      }
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('wxxy/widget_status'),
            (call) async {
      if (call.method == 'renderNow') return <String, int>{};
      if (call.method == 'pinCountdown') return true;
      return null;
    });
  });
  test('旧背景值跨版本保留，尺寸和类型独立，天气不继承旧全局值', () async {
    store['pocket_opacity'] = 55;
    for (final kind in [
      'schedule_small',
      'schedule_medium',
      'schedule_large',
      'exam',
      'countdown',
      'card'
    ]) {
      expect(await WidgetOpacity.read(kind), 55);
    }
    expect(await WidgetOpacity.read('weather'), 100);
    await WidgetOpacity.save('schedule_medium', 0);
    await WidgetOpacity.save('weather', 85);
    await WidgetOpacity.save('exam', 120);
    expect(await WidgetOpacity.read('schedule_small'), 55);
    expect(await WidgetOpacity.read('schedule_medium'), 0);
    expect(await WidgetOpacity.read('schedule_large'), 55);
    expect(await WidgetOpacity.read('card'), 55);
    expect(await WidgetOpacity.read('weather'), 85);
    expect(await WidgetOpacity.read('exam'), 100);
    expect(store['pocket_opacity'], 55);
  });
}
