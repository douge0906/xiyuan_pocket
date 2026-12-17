import 'package:flutter/widgets.dart';
import 'app_theme.dart';

/// 首页只保留页标题、正文、辅助信息三档。角色差异优先使用字重与颜色。
abstract final class HomeScale {
  static const headline = AppTheme.fontDisplay;
  static const body = AppTheme.fontTitle;
  static const meta = AppTheme.fontSmall;
  static const side = 20.0;
  static const gap = 12.0;
  static const block = EdgeInsets.fromLTRB(side, 0, side, gap);
  static const header = EdgeInsets.fromLTRB(side, 16, side, gap);
}
