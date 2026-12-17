/// 学分允许 0.25 等小数。仅清理浮点累加噪声和末尾零，不改变计算值。
String creditText(num value) {
  if (!value.isFinite) return '—';
  return double.parse(value.toStringAsPrecision(14))
      .toString()
      .replaceFirst(RegExp(r'\.0$'), '');
}
