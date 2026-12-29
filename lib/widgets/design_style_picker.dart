import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'ink_drop_theme_flip.dart';
import 'style_chrome.dart';
import 'settings_rows.dart';

/// 引导和设置共享同一组预览。只有缩略图固定比例，风格名称跟随系统字号。
class DesignStylePicker extends StatelessWidget {
  const DesignStylePicker(
      {super.key, required this.selected, required this.onChanged});

  final AppDesignStyle selected;
  final ValueChanged<AppDesignStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final english = AppLocale.current == AppLanguage.en;
    return ValueListenableBuilder<NativeFinish>(
        valueListenable: AppTheme.nativeFinishNotifier,
        builder: (context, finish, _) =>
            LayoutBuilder(builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final columns =
                  constraints.maxWidth >= 260 && scale <= 1.35 ? 2 : 1;
              final rows = <Widget>[];
              const styles = AppDesignStyle.values;
              for (var i = 0; i < styles.length; i += columns) {
                final group = styles.skip(i).take(columns);
                rows.add(SettingsPreviewRow(columns: columns, children: [
                  for (final style in group) _tile(context, style, english),
                ]));
                if (selected == AppDesignStyle.native &&
                    group.contains(selected)) {
                  rows.add(_nativeOptions(context, finish, columns == 1));
                }
              }
              return Column(spacing: 12, children: rows);
            }));
  }

  Future<void> _apply(NativeFinish next) async {
    if (AppTheme.nativeFinish == next) return;
    await InkDropThemeFlip.flip(() => AppTheme.setNativeFinish(next));
    if (AppTheme.nativeFinish == next) {
      await StorageService.saveNativeFinish(next.id);
    }
  }

  Widget _nativeOptions(BuildContext context, NativeFinish finish, bool stack) {
    final t = context.tokens;
    final options = [
      for (final option in NativeFinish.values)
        Semantics(
          selected: finish == option,
          inMutuallyExclusiveGroup: true,
          button: true,
          child: Material(
            color: option == finish ? t.ctaFill : t.solidSurface,
            shape: StadiumBorder(
                side: BorderSide(
                    color: option == finish ? t.ctaFill : t.hairline)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _apply(option),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                            option == finish
                                ? Icons.check_rounded
                                : (option == NativeFinish.glass
                                    ? Icons.blur_on
                                    : Icons.tonality),
                            size: 18,
                            color: option == finish
                                ? t.buttonInk
                                : t.inkSecondary),
                        const SizedBox(width: 5),
                        Flexible(
                            child: Text(S.tr(option.label),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color:
                                        option == finish ? t.buttonInk : t.ink,
                                    fontSize: AppTheme.fontSmall,
                                    fontWeight: FontWeight.w600))),
                      ]),
                ),
              ),
            ),
          ),
        ),
    ];
    return stack
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [options.first, const SizedBox(height: 8), options.last])
        : Row(children: [
            Expanded(child: options.first),
            const SizedBox(width: 12),
            Expanded(child: options.last)
          ]);
  }

  Widget _tile(BuildContext context, AppDesignStyle style, bool english) {
    final active = style == selected;
    final t = context.tokens;
    final accent =
        t.style.isClassic && !t.isAiry ? context.textPrimary : t.accent;
    final label = english ? style.englishLabel : style.label;
    final radius =
        BorderRadius.circular(style == AppDesignStyle.stompboxGig ? 3 : 16);
    return Semantics(
      button: true,
      selected: active,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: () => onChanged(style),
      child: Material(
        color: context.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
              color: active ? accent : context.borderColor,
              width: active ? 2 : 1),
        ),
        child: InkWell(
          key: ValueKey('style-${style.id}'),
          borderRadius: radius,
          onTap: () => onChanged(style),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: AspectRatio(
                        aspectRatio: 1.6,
                        child: FittedBox(
                          child: SizedBox(
                            width: 153.6,
                            height: 96,
                            child: MediaQuery.withNoTextScaling(
                              child: DesignStyleMiniPreview(
                                  style: style, isDark: context.isDark),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (active)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: context.surfaceColor,
                            shape: BoxShape.circle),
                        child: Icon(Icons.check_circle_rounded,
                            color: accent, size: 22),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: context.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: AppTheme.fontSmall)),
                const SizedBox(height: 3),
                Text(
                    S.tr(style.isClassic && t.isAiry
                        ? '轻盈紫'
                        : style == AppDesignStyle.native
                            ? (!active
                                ? '玻璃与铬 · 两种材质'
                                : AppTheme.nativeFinish == NativeFinish.glass
                                    ? '清透折射 · 悬浮底栏'
                                    : style.tagline)
                            : style.tagline),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: context.textSecondary,
                        fontSize: AppTheme.fontCaption)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
