import 'package:flutter/material.dart';

import 'deer_art.dart';

/// 首页待办使用清单，全部完成时切换为捧着勾选徽章的锡小鹿。
class EmptyTodoArt extends StatelessWidget {
  const EmptyTodoArt({super.key, required this.color, this.size = 92});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      DeerArt(EmptyArtVariant.todo, size: size, color: color);
}
