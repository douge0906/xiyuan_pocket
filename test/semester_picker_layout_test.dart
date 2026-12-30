import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/semester_picker.dart';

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
    (Size(740, 320), 1.6)
  ]) {
    for (final en in [false, true]) {
      testWidgets('白色学期滚轮 $size × $scale · en=$en，可取消和确认选择', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
        addTearDown(t.view.reset);
        if (en) await AppLocale.setLanguage(AppLanguage.en);
        final labels = recentSemesterLabels();
        expect(labels, hasLength(8));
        int? result;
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
                          result = await showSemesterPicker(ctx,
                              labels: labels, currentIndex: 0);
                        },
                        child: const Text('Open'))))));
        Future<void> open() async {
          await t.tap(find.text('Open'));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(t.widget<Dialog>(find.byType(Dialog)).backgroundColor,
              Colors.white);
          expect(find.byType(CupertinoPicker), findsOneWidget);
          expect(find.text(labels.first), findsOneWidget);
          expect(find.text(S.tr('确定')).hitTestable(), findsOneWidget);
          expect(find.text(S.tr('取消')).hitTestable(), findsOneWidget);
        }

        await open();
        await t.tap(find.text(S.tr('取消')));
        await t.pumpAndSettle();
        expect(result, isNull);
        await open();
        final picker = t.widget<CupertinoPicker>(find.byType(CupertinoPicker));
        picker.scrollController!.jumpToItem(1);
        await t.pumpAndSettle();
        await t.tap(find.text(S.tr('确定')));
        await t.pumpAndSettle();
        expect(result, 1);
        expect(t.takeException(), isNull);
      });
    }
  }
}
