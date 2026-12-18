import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/pages/weather_settings_page.dart';
import 'package:xiyuan_pocket/services/weather_preferences.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('窄屏天气设置保存偏好，通知默认关闭，独立开关，暗色=$dark', (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      WeatherPreferences.values.value = WeatherPreferences.defaults;
      Map<dynamic, dynamic>? saved;
      var blocked = false;
      var checks = 0;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(WeatherPreferences.channel, (call) async {
        if (call.method == 'read') return <String, int>{};
        if (call.method == 'allowed') {
          checks++;
          return true;
        }
        if (blocked) throw PlatformException(code: 'blocked');
        saved = call.arguments as Map;
        return null;
      });
      await tester.pumpWidget(MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.4)),
              child: child!),
          home: const WeatherSettingsPage()));
      await tester.pumpAndSettle();
      expect(WeatherPreferences.on('brief'), isFalse);
      expect(WeatherPreferences.on('notifyRain'), isFalse);
      expect(checks, 0);
      expect(saved, isNull);
      Future<void> tap(String text) async {
        final f = find.text(text);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap('30 分钟');
      expect(saved!['lead'], 30);
      await tap('出门带伞');
      expect(find.text('结合课表提醒'), findsNothing);
      expect(checks, 0);
      await tap('每日天气简报');
      expect(saved!['brief'], 1);
      expect(saved!['notifyRain'], 0);
      await tap('09:00');
      expect(saved!['hour'], 9);
      await tap('每日天气简报');
      blocked = true;
      await tap('降水提醒');
      expect(WeatherPreferences.on('notifyRain'), isFalse);
      expect(find.text('打开系统通知设置'), findsOneWidget);
      blocked = false;
      await tap('降水提醒');
      expect(saved!['notifyRain'], 1);
      expect(saved!['brief'], 0);
      expect(tester.takeException(), isNull);
    });
  }
}
