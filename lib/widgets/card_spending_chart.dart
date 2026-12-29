import 'app_card.dart';
import 'package:flutter/material.dart';

import '../services/dorm_service.dart';
import '../theme/app_theme.dart';
import '../services/app_locale.dart';

/// 一卡通「每日消费」趋势（最近 7 天，柱状）。
///
/// 数据来自已加载的交易明细（分页），聚合口径：**只算支出**，按自然日求和。
/// 明细不够两天时整块不显示 —— 宁可不画，也不画一张只有一根柱子的"趋势"。
class CardSpendingChart extends StatefulWidget {
  const CardSpendingChart(
      {super.key, required this.items, this.hasMore = false});
  final bool hasMore;

  final List<CardTxn> items;

  @override
  State<CardSpendingChart> createState() => _CardSpendingChartState();
}

class _CardSpendingChartState extends State<CardSpendingChart> {
  DateTime? _selected;

  /// 从平台时间串里取日期（兼容 `2026-10-26 12:34` 与 `20261026...` 两种写法）。
  static DateTime? _dayOf(String raw) {
    final m = RegExp(r'(\d{4})-?(\d{2})-?(\d{2})').firstMatch(raw);
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }

  /// 最近 [days] 天每天支出（元），按日期升序。
  List<({DateTime day, double spent})> _daily(int days) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final buckets = <DateTime, double>{};
    for (var i = days - 1; i >= 0; i--) {
      buckets[today.subtract(Duration(days: i))] = 0;
    }
    for (final t in widget.items) {
      if (t.isIncome) continue; // 只统计消费
      final d = _dayOf(t.time);
      if (d == null) continue;
      final key = DateTime(d.year, d.month, d.day);
      if (!buckets.containsKey(key)) continue; // 超出窗口
      buckets[key] = buckets[key]! + t.amountYuan;
    }
    final list = buckets.entries
        .map((e) => (day: e.key, spent: e.value))
        .toList()
      ..sort((a, b) => a.day.compareTo(b.day));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final data = _daily(7);
    final spentDays = data.where((e) => e.spent > 0).length;
    // 至少两天有消费才画，否则说明不了趋势
    if (spentDays < 2) return const SizedBox.shrink();

    final partial = widget.hasMore &&
        !widget.items
            .any((t) => _dayOf(t.time)?.isBefore(data.first.day) ?? false);
    final total = data.fold<double>(0, (a, e) => a + e.spent);
    final maxV = data.map((e) => e.spent).reduce((a, b) => a > b ? a : b);

    final t = context.tokens;
    final selected = data.where((e) => e.day == _selected).firstOrNull;
    String detail(({DateTime day, double spent}) e) {
      final date = '${e.day.month}/${e.day.day}';
      if (partial && e.spent == 0) {
        return S.trArgs('{day} 流水未加载完整', {'day': date});
      }
      return S.trArgs(partial ? '{day} 已加载支出 ¥{n}' : '{day} 支出 ¥{n}', {
        'day': date,
        'n': e.spent.toStringAsFixed(2),
      });
    }

    final title = Text(S.tr('消费趋势'),
        style: TextStyle(
            fontSize: AppTheme.fontBody,
            fontWeight: FontWeight.w600,
            color: context.textPrimary));
    final summary = Text(
        S.trArgs(partial ? '近 7 天已加载 ¥{n}' : '近 7 天 共 ¥{n}',
            {'n': total.toStringAsFixed(2)}),
        style: TextStyle(
            fontSize: AppTheme.fontSmall,
            fontWeight: FontWeight.w600,
            color: context.textSecondary));
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      radius: AppTheme.radiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (t.isAiry)
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [title, summary],
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                title,
                const SizedBox(width: 8),
                Flexible(child: summary)
              ],
            ),
          if (partial)
            Text(S.tr('流水尚未加载完，图表仅统计已加载的记录。'),
                style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    color: context.textSecondary)),
          SizedBox(height: t.isAiry ? 8 : 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final e in data)
                Expanded(
                  child: t.isAiry
                      ? Semantics(
                          label: detail(e),
                          button: true,
                          selected: e.day == _selected,
                          excludeSemantics: true,
                          onTap: () => _select(e.day),
                          child: Material(
                            color: e.day == _selected
                                ? t.successWash
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(t.radiusSm),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _select(e.day),
                              child: Container(
                                alignment: Alignment.bottomCenter,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                constraints: BoxConstraints(
                                    minHeight: 75 +
                                        MediaQuery.textScalerOf(context)
                                                .scale(AppTheme.fontCaption) *
                                            3),
                                child: _dayBar(context, e.day, e.spent, maxV,
                                    unknown: partial && e.spent == 0),
                              ),
                            ),
                          ),
                        )
                      : _dayBar(context, e.day, e.spent, maxV,
                          unknown: partial && e.spent == 0),
                ),
            ],
          ),
          SizedBox(height: t.isAiry ? 4 : 8),
          Center(
            child: Text(
              t.isAiry && selected != null
                  ? detail(selected)
                  : [
                      S.trArgs('峰值 ¥{n}', {'n': maxV.toStringAsFixed(2)}),
                      if (t.isAiry) S.tr('点按查看每日支出'),
                    ].join(' · '),
              textAlign: t.isAiry ? TextAlign.center : null,
              style: TextStyle(
                  fontSize: t.isAiry && selected != null
                      ? AppTheme.fontSmall
                      : AppTheme.fontCaption,
                  color: t.isAiry && selected != null
                      ? t.success
                      : context.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  void _select(DateTime day) {
    setState(() => _selected = day == _selected ? null : day);
  }

  /// 缺页时，空缺日用横线表示。完整记录中没有消费的日子用圆点表示。
  Widget _dayBar(BuildContext context, DateTime day, double value, double peak,
      {required bool unknown}) {
    final accent = context.designStyle.isClassic
        ? context.successColor
        : context.actionColor;
    final highest = value == peak;
    final labelStyle = TextStyle(
        fontSize: AppTheme.fontCaption,
        fontWeight: highest ? FontWeight.bold : FontWeight.w500,
        color: highest
            ? Color.lerp(accent, context.textPrimary, .40)
            : context.textSecondary);
    final amount = value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value > 0) ...[
          FittedBox(
              fit: BoxFit.scaleDown, child: Text(amount, style: labelStyle)),
          const SizedBox(height: 4),
        ],
        if (unknown)
          Text('—', style: labelStyle)
        else if (value == 0)
          Icon(Icons.circle, size: 4, color: context.textTertiary)
        else
          FractionallySizedBox(
            widthFactor: .52,
            child: Container(
              height: (54 * value / peak).clamp(3.0, 54.0),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                color: accent.withValues(alpha: highest ? 1 : .42),
              ),
            ),
          ),
        const SizedBox(height: 5),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('${day.month}/${day.day}', style: labelStyle)),
        ),
      ],
    );
  }
}
