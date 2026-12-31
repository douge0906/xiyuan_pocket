import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/course_time_picker.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(320, 600), 2.0),
    (Size(320, 320), 2.0),
    (Size(320, 266), 2.0),
    (Size(740, 320), 1.6)
  ]) {
    for (final en in [false, true]) {
      testWidgets('白色时间滚轮 $size × $scale · en=$en，可取消和确认选择', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
        addTearDown(t.view.reset);
        if (en) await AppLocale.setLanguage(AppLanguage.en);
        TimeOfDay? result;
        await t.pumpWidget(MaterialApp(
            theme: en ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: Scaffold(
                body: Builder(
                    builder: (ctx) => TextButton(
                        onPressed: () async {
                          result = await showCourseTimePicker(
                              context: ctx,
                              initialTime: const TimeOfDay(hour: 8, minute: 5),
                              helpText: S.tr('选择时间'));
                        },
                        child: const Text('Open'))))));
        Future<void> open() async {
          await t.tap(find.text('Open'));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(t.widget<Dialog>(find.byType(Dialog)).backgroundColor,
              Colors.white);
          final wheels = find.byType(CupertinoPicker);
          expect(wheels, findsNWidgets(2));
          expect(
              t
                  .widget<CupertinoPicker>(wheels.first)
                  .scrollController!
                  .selectedItem,
              8);
          expect(
              t
                  .widget<CupertinoPicker>(wheels.last)
                  .scrollController!
                  .selectedItem,
              5);
          expect(t.getSize(wheels.first).height, greaterThanOrEqualTo(80.0));
          expect(find.byTooltip(S.tr('关闭')).hitTestable(), findsOneWidget);
          expect(find.text(S.tr('确定')).hitTestable(), findsOneWidget);
          expect(find.text(S.tr('取消')).hitTestable(), findsOneWidget);
        }

        await open();
        await t.tap(find.text(S.tr('取消')));
        await t.pumpAndSettle();
        expect(result, isNull);
        await open();
        t
            .widget<CupertinoPicker>(find.byType(CupertinoPicker).first)
            .scrollController!
            .jumpToItem(23);
        t
            .widget<CupertinoPicker>(find.byType(CupertinoPicker).last)
            .scrollController!
            .jumpToItem(59);
        await t.pumpAndSettle();
        await t.tap(find.text(S.tr('确定')));
        await t.pumpAndSettle();
        expect(result, const TimeOfDay(hour: 23, minute: 59));
        expect(t.takeException(), isNull);
      });
    }
  }
}
