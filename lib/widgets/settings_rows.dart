import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../services/app_locale.dart';
import 'app_card.dart';
import 'liquid_chrome.dart';

extension SettingsInk on BuildContext {
  Color get settingsAccent => actionColor;
}

/// 设置类页面共用的行组件（v1.0.9 收口）。
///
/// 为什么单独抽出来：设置页 / 通用设置页 / 外观与个性化页以前各写一套
/// 「一行 = 图标 + 标题 + 右侧值 + ›」的代码，三份实现渐渐跑偏（左边距
/// 16 / 14 / 20 都有，右侧值字号 12 / 13 都有）。这里定成唯一真源，
/// 三个页面都用同一份，改一次全站一起变。

/// 分组标题（只留一行小字，不带任何说明）。
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppTheme.fontSmall,
          fontWeight: FontWeight.w600,
          letterSpacing: context.tokens.isAiry ? .2 : 1.2,
          color: context.tokens.isAiry
              ? context.textSecondary
              : context.textTertiary,
        ),
      ),
    );
  }
}

/// 设置卡片外壳：一行一行的纵向列表，靠外层圆角阴影与页面区分。
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 少量外观预览卡片按同行最高的内容排版，单列和最后一行不拉伸卡宽。
class SettingsPreviewRow extends StatelessWidget {
  const SettingsPreviewRow(
      {super.key, required this.columns, required this.children});

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            for (final child in children) Expanded(child: child),
            for (var i = children.length; i < columns; i++) const Spacer(),
          ],
        ),
      );
}

/// 卡片内分隔线：第一行之前不加。
List<Widget> settingsWithDividers(BuildContext context, List<Widget> rows) {
  final t = context.tokens;
  final out = <Widget>[];
  for (var i = 0; i < rows.length; i++) {
    if (i > 0) {
      out.add(Divider(
        height: 1,
        thickness: t.dividerThickness,
        indent: t.isAiry
            ? 54
            : t.style.isClassic
                ? 48
                : t.dividerIndent,
        endIndent: t.isAiry ? 14 : null,
        color: t.isAiry ? t.hairline : context.borderColor,
      ));
    }
    out.add(rows[i]);
  }
  return out;
}

/// 跳转型一行。当前值靠右，关键词等可编辑内容只显示一行预览。
class SettingsEntryRow extends StatelessWidget {
  const SettingsEntryRow({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.preview,
    this.trailingIcon = Icons.chevron_right,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String? preview;
  final IconData trailingIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: _SettingsRow(
          icon: icon,
          title: title,
          value: value,
          preview: preview,
          trailing: Icon(trailingIcon, size: 20, color: context.textTertiary),
        ),
      );
}

/// 就地操作一行，保留开关、步进器等控件本身的点击范围。
class SettingsInlineRow extends StatelessWidget {
  const SettingsInlineRow({
    super.key,
    required this.icon,
    required this.title,
    required this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) =>
      _SettingsRow(icon: icon, title: title, trailing: trailing);
}

/// 标题、图标及分隔线对齐。短值按实际宽度排版，大字体时整行可以长高。
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.trailing,
    this.value,
    this.preview,
  });

  final IconData icon;
  final String title;
  final Widget trailing;
  final String? value;
  final String? preview;

  Widget _leading(BuildContext context) {
    final t = context.tokens;
    if (!t.isAiry) {
      return Icon(icon,
          size: 20,
          color:
              t.useBareIcons ? context.textSecondary : context.settingsAccent);
    }
    final tone = switch (icon) {
      Icons.notifications_active_outlined ||
      Icons.notifications_none_rounded ||
      Icons.wb_sunny_outlined ||
      Icons.campaign_outlined =>
        t.warning,
      Icons.sync_rounded ||
      Icons.privacy_tip_outlined ||
      Icons.checklist_rtl_rounded ||
      Icons.system_update_outlined =>
        t.success,
      Icons.widgets_outlined ||
      Icons.view_compact_outlined ||
      Icons.translate_rounded ||
      Icons.description_outlined ||
      Icons.mail_outline_rounded =>
        t.info,
      Icons.favorite_border_rounded => t.danger,
      _ => t.actionInk,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: tone.withValues(alpha: context.isDark ? .16 : .09),
      ),
      child: SizedBox.square(
          dimension: 30, child: Icon(icon, color: tone, size: 18)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final airy = context.tokens.isAiry;
    final label = Text(title,
        style:
            TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary));
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: airy ? 14 : 16, vertical: airy ? 4 : 2),
        child: Row(
          children: [
            _leading(context),
            SizedBox(width: airy ? 10 : 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: preview != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                            label,
                            const SizedBox(height: 2),
                            Text(preview!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    color: context.textSecondary)),
                          ])
                    : value == null || value!.isEmpty
                        ? label
                        : airy
                            ? Wrap(
                                spacing: 8,
                                runSpacing: 2,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  label,
                                  Text(value!,
                                      style: TextStyle(
                                          fontSize: AppTheme.fontSmall,
                                          color: context.textSecondary)),
                                ],
                              )
                            : LayoutBuilder(
                                builder: (context, box) => Row(children: [
                                      Expanded(child: label),
                                      const SizedBox(width: 8),
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                            maxWidth: box.maxWidth * .48),
                                        child: Text(value!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: AppTheme.fontSmall,
                                                color: context.textTertiary)),
                                      ),
                                    ])),
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// 单选项居中显示。仅列表滚动，关闭按钮始终可见。
Future<T?> chooseSetting<T extends Object>(
  BuildContext context, {
  required String title,
  required T current,
  required List<(T, String)> options,
}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.surfaceColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: ctx.borderColor),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        style: TextStyle(
                            color: ctx.textPrimary,
                            fontSize: AppTheme.fontTitle,
                            fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: S.tr('关闭'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ]),
            ),
            Divider(height: 1, color: ctx.borderColor),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  for (final (value, label) in options)
                    Semantics(
                      selected: value == current,
                      inMutuallyExclusiveGroup: true,
                      child: InkWell(
                        onTap: () => Navigator.of(ctx).pop(value),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 8),
                            child: Row(children: [
                              Expanded(
                                  child: Text(label,
                                      style: TextStyle(
                                        fontSize: AppTheme.fontBody,
                                        color: ctx.textPrimary,
                                        fontWeight: value == current
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                      ))),
                              const SizedBox(width: 8),
                              SizedBox(
                                  width: 22,
                                  child: value == current
                                      ? Icon(Icons.check_rounded,
                                          size: 22, color: ctx.settingsAccent)
                                      : null),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );

/// 字号 `-_18_+` 步进器。
///
/// 为什么不用滑杆：18 号是标准锚点，用户心里想的是「比现在大两号」，
/// 不是「0.87 倍」。步进器每点一下 +1 号，落点是整数，说得清也记得住。
class SettingsStepper extends StatelessWidget {
  const SettingsStepper({
    super.key,
    required this.value,
    required this.onChanged,
    // v1.0.9：默认值原来是 14/24，但 `UiPrefs.setFontSizeNumber` 会把
    // 字号夹到 textScale 的 [0.85, 1.30] → 实际可达范围是 **15..23**。
    // 于是显示 15 时按「−」永远没反应、显示 23 时按「+」永远没反应，
    // 按钮却是高亮的 —— 用户会觉得「按钮坏了」。
    this.min = 15,
    this.max = 23,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget btn(IconData icon, bool enabled, VoidCallback onTap) {
      if (t.isNativeChrome) {
        return LiquidChromeMetalButton(
          onTap: enabled ? onTap : null,
          tone: LiquidChromeMetalTone.silver,
          borderRadius: 999,
          width: 30,
          height: 30,
          padding: EdgeInsets.zero,
          elevated: false,
          child: Icon(
            icon,
            size: 18,
            color: enabled ? t.ink : t.inkTertiary,
          ),
        );
      }
      return InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon,
              size: 20,
              color: enabled ? context.settingsAccent : context.textTertiary),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(Icons.remove_rounded, value > min, () => onChanged(value - 1)),
        SizedBox(
          width: 34,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.fontBody,
              fontWeight: FontWeight.w600,
              color: context.textPrimary,
            ),
          ),
        ),
        btn(Icons.add_rounded, value < max, () => onChanged(value + 1)),
      ],
    );
  }
}

Future<bool> confirmSetting(
  BuildContext context,
  String title,
  String message,
  String action, {
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Expanded(child: Text(title)),
          IconButton(
            tooltip: S.tr('关闭'),
            onPressed: () => Navigator.of(ctx).pop(false),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
        scrollable: true,
        content: Text(message, style: const TextStyle(height: 1.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: ctx.dangerColor,
                    foregroundColor: AppTheme.foregroundOn(ctx.dangerColor),
                  )
                : null,
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

/// 折叠组与设置页使用同一套卡片、图标和主题色。
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard(
      {super.key,
      required this.title,
      required this.icon,
      required this.children,
      this.initiallyExpanded = false,
      this.subtitle,
      this.warning = false});
  final Widget title;
  final IconData icon;
  final List<Widget> children;
  final bool initiallyExpanded, warning;
  final Widget? subtitle;
  @override
  Widget build(BuildContext context) {
    final ink = warning ? context.dangerColor : context.actionColor;
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SettingsCard(children: [
          ExpansionTile(
              initiallyExpanded: initiallyExpanded,
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              shape: const Border(),
              collapsedShape: const Border(),
              textColor: context.textPrimary,
              collapsedTextColor: context.textPrimary,
              iconColor: ink,
              collapsedIconColor: context.textSecondary,
              leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                      color: ink.withValues(alpha: .09),
                      borderRadius:
                          BorderRadius.circular(context.tokens.radiusMd)),
                  child: Icon(icon, color: ink, size: 21)),
              title: DefaultTextStyle.merge(
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 16),
                  child: title),
              subtitle: subtitle,
              children: [
                Divider(height: 1, color: context.borderColor),
                ...children,
                const SizedBox(height: 6)
              ])
        ]));
  }
}
