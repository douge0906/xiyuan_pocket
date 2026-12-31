import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 新建页原地切换内容，批量改期和独立提醒则单独显示相同的选择面板。
Widget taskDateDialog(BuildContext context, DatePickPanel panel) => Dialog(
    backgroundColor: context.cardColor,
    surfaceTintColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: BorderSide(color: context.borderColor)),
    child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 410),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10), child: panel)));

Future<DateTime?> pickTaskDate(BuildContext context,
    {required DateTime initial}) {
  final now = DateTime.now();
  return showDialog<DateTime>(
      context: context,
      builder: (ctx) => taskDateDialog(
          ctx,
          DatePickPanel(
              initial: initial,
              first: DateUtils.dateOnly(now),
              last: DateTime(now.year + 5),
              onCancel: () => Navigator.pop(ctx),
              onConfirm: (day) => Navigator.pop(ctx, day))));
}

/// 极简日期选择面板（2026-10-18 新增）。
///
/// 选择面板只负责日期和导航，外层处理关闭、确认和返回。
///
/// 风格与全站一致：纯白底、1px 细边框、20 圆角、无阴影、只有主色 + 两级灰。
/// 超出 [first]~[last] 的日期置灰且不可点；选中项为主色实心圆；今天为主色细环。
class DatePickPanel extends StatefulWidget {
  const DatePickPanel({
    super.key,
    required this.initial,
    required this.first,
    required this.last,
    required this.onCancel,
    required this.onConfirm,
  });

  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final VoidCallback onCancel;
  final ValueChanged<DateTime> onConfirm;

  @override
  State<DatePickPanel> createState() => _DatePickPanelState();
}

class _DatePickPanelState extends State<DatePickPanel> {
  static const _weekCn = ['一', '二', '三', '四', '五', '六', '日'];
  static const _weekEn = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  final _selectedCell = GlobalKey();
  late DateTime _sel;
  late int _preferredDay;

  DateTime get _first => DateUtils.dateOnly(widget.first);
  DateTime get _last => DateUtils.dateOnly(widget.last);

  DateTime _limit(DateTime date) {
    final day = DateUtils.dateOnly(date);
    return day.isBefore(_first)
        ? _first
        : day.isAfter(_last)
            ? _last
            : day;
  }

  @override
  void initState() {
    super.initState();
    _sel = _limit(widget.initial);
    _preferredDay = _sel.day;
    _reveal();
  }

  // 横屏时只有日历网格滚动，始终把已选日期带入视口。
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cell = _selectedCell.currentContext;
      if (mounted && cell != null) {
        Scrollable.ensureVisible(cell, alignment: .5);
      }
    });
  }

  void _choose(DateTime day, {bool keepDay = false}) {
    setState(() {
      _sel = _limit(day);
      if (!keepDay) _preferredDay = _sel.day;
    });
  }

  void _shift(int delta) {
    final target = DateTime(_sel.year, _sel.month + delta);
    final last = DateUtils.getDaysInMonth(target.year, target.month);
    _choose(
        DateTime(target.year, target.month,
            _preferredDay > last ? last : _preferredDay),
        keepDay: true);
    _reveal();
  }

  @override
  Widget build(BuildContext context) {
    final days = DateUtils.getDaysInMonth(_sel.year, _sel.month);
    final first = DateTime(_sel.year, _sel.month);
    final last = DateTime(_sel.year, _sel.month, days);
    final offset = first.weekday - 1;
    final now = DateUtils.dateOnly(DateTime.now());
    return LayoutBuilder(builder: (context, box) {
      final compact = box.maxHeight < 390;
      final title = S.tr('选择日期');
      final close = IconButton(
          icon: const Icon(Icons.close_rounded, size: 20),
          tooltip: S.tr('关闭'),
          onPressed: widget.onCancel);
      final dates = Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1 - offset; i <= days; i += 7)
          Row(children: [
            for (var d = i; d < i + 7; d++)
              Expanded(
                  child: d < 1 || d > days
                      ? const SizedBox.shrink()
                      : _day(DateTime(_sel.year, _sel.month, d), now)),
          ]),
      ]);
      final header = Row(children: [
        _arrow(false, first.isAfter(_first)),
        Expanded(
            child: Center(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                        S.trArgs(
                            '{y} 年 {m} 月', {'y': _sel.year, 'm': _sel.month}),
                        style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary))))),
        _arrow(true, last.isBefore(_last)),
        if (compact) close,
      ]);
      final weekday = Row(children: [
        for (final (i, w) in _weekCn.indexed)
          Expanded(
              child: Center(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                              AppLocale.current == AppLanguage.en
                                  ? _weekEn[i]
                                  : w,
                              semanticsLabel: S.tr(w),
                              style: TextStyle(
                                  fontSize: AppTheme.fontCaption,
                                  color: context.textSecondary)))))),
      ]);
      final actions = Row(children: [
        Expanded(
            child: _button(S.tr('今天'), () {
          _choose(now);
          _reveal();
        })),
        const SizedBox(width: 6),
        Expanded(child: _button(S.tr('取消'), widget.onCancel)),
        const SizedBox(width: 6),
        Expanded(
            child: _button(S.tr('确定'), () => widget.onConfirm(_sel),
                primary: true)),
      ]);
      if (box.maxHeight < 168) {
        return SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [header, weekday, dates, actions]));
      }
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (!compact)
          Row(children: [
            Expanded(
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(title,
                            style: TextStyle(
                                fontSize: AppTheme.fontHeading,
                                fontWeight: FontWeight.w600,
                                color: context.textPrimary))))),
            close,
          ]),
        header,
        weekday,
        const SizedBox(height: 4),
        Flexible(child: SingleChildScrollView(child: dates)),
        Divider(height: compact ? 8 : 16, color: context.borderColor),
        actions,
      ]);
    });
  }

  Widget _button(String label, VoidCallback onPressed, {bool primary = false}) {
    final child = FittedBox(fit: BoxFit.scaleDown, child: Text(label));
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
    );
    return primary
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : TextButton(onPressed: onPressed, style: style, child: child);
  }

  Widget _arrow(bool next, bool enabled) => IconButton(
        tooltip: S.tr(next ? '下个月' : '上个月'),
        icon: Icon(
            next ? Icons.chevron_right_rounded : Icons.chevron_left_rounded),
        onPressed: enabled ? () => _shift(next ? 1 : -1) : null,
      );

  Widget _day(DateTime day, DateTime today) {
    final active = day == _sel;
    final current = day == today;
    final enabled = !day.isBefore(_first) && !day.isAfter(_last);
    final accent = context.actionColor;
    final fg = active
        ? AppTheme.foregroundOn(accent)
        : !enabled
            ? context.textTertiary.withValues(alpha: .42)
            : current
                ? accent
                : context.textPrimary;
    final label = S.trArgs('{m} 月 {d} 日 · 周{wd}',
        {'m': day.month, 'd': day.day, 'wd': S.tr(_weekCn[day.weekday - 1])});
    void choose() => _choose(day);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: current ? '${S.tr('今天')} · $label' : label,
      excludeSemantics: true,
      onTap: enabled ? choose : null,
      child: InkWell(
        key: ValueKey('pick-day-${day.year}-${day.month}-${day.day}'),
        borderRadius: BorderRadius.circular(22),
        onTap: enabled ? choose : null,
        child: SizedBox(
          key: active ? _selectedCell : null,
          height: 44,
          child: Center(
              child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active ? accent : Colors.transparent,
                      border: current && !active
                          ? Border.all(color: accent)
                          : null),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${day.day}',
                          style: TextStyle(
                              fontSize: AppTheme.fontBody,
                              fontWeight:
                                  active ? FontWeight.w600 : FontWeight.w400,
                              color: fg))))),
        ),
      ),
    );
  }
}
