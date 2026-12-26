import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/cainiao/code128.dart';

/// 一维条码（Code 128）视图：按可用宽度平均铺满，黑条白底。
///
/// 供身份码亮码使用：[width] 内自适应模块宽度，不指定就会铺满父级宽度。
class Code128View extends StatelessWidget {
  const Code128View({
    super.key,
    required this.data,
    this.height = 72,
    this.color = Colors.black,
  });

  final String data;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final modules = code128Modules(data);
    if (modules.isEmpty) {
      return SizedBox(
        height: height,
        child: const Center(
          child: Text(
            '无法生成条码',
            style: TextStyle(fontSize: 12, color: Colors.black45),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _Code128Painter(modules: modules, color: color),
      ),
    );
  }
}

class _Code128Painter extends CustomPainter {
  _Code128Painter({required this.modules, required this.color});

  final List<bool> modules;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / modules.length;
    final paint = Paint()..color = color;
    // 合并相邻黑条，减少绘制次数。
    var i = 0;
    while (i < modules.length) {
      if (!modules[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < modules.length && modules[j]) {
        j++;
      }
      canvas.drawRect(Rect.fromLTWH(i * w, 0, (j - i) * w, size.height), paint);
      i = j;
    }
  }

  @override
  bool shouldRepaint(_Code128Painter oldDelegate) =>
      oldDelegate.color != color || !listEquals(oldDelegate.modules, modules);
}
