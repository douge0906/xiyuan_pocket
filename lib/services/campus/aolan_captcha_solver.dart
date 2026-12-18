import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;

/// 奥蓝将四位数字按固定间距绘制。模板来自该站样本中的 2–9，
/// 超出样本范围或区分度不足时交给用户手动输入。
abstract final class AolanCaptchaSolver {
  static const _digitWidth = 10;
  static const _digitHeight = 14;
  static const _inkThreshold = 170 / 255;
  static const _distanceLimit = 14;
  static const _separation = 8;

  // 每三个十六进制字符表示一个字形行的 10 个像素，按 2–9 排列。
  static const _encodedTemplates = [
    '00007008818c1001800c006003001800c0060fe000', // 2
    '0000f01881881000800600c00800800820c603c000', // 3
    '0000800c00e00e00d00d804c0460fe060020020000', // 4
    '0001f80180080080fc08c1801001800860c4078000', // 5
    '0000e019810800c07c08c1841860860840cc078000', // 6
    '0003fc1800c0040060020030010018008008008000', // 7
    '0000f018810c10c08807808c08618608604c078000', // 8
    '0000700880841841841840cc0f80c004606403c000', // 9
  ];
  static final _templates = [
    for (final bits in _encodedTemplates)
      List.generate(
        _digitHeight,
        (row) => int.parse(bits.substring(3 * row, 3 * row + 3), radix: 16),
        growable: false,
      ),
  ];

  static String? solve(Uint8List bytes) {
    final image.Image? captcha;
    try {
      captcha = image.decodePng(bytes);
    } catch (_) {
      return null;
    }
    if (captcha == null || captcha.width != 104 || captcha.height != 20) {
      return null;
    }
    final answer = StringBuffer();
    for (var position = 0; position < 4; position++) {
      final digit = _match(captcha, 4 + position * 20);
      if (digit == null) return null;
      answer.write(digit);
    }
    return answer.toString();
  }

  static int? _match(image.Image captcha, int left) {
    final mask = List<int>.filled(_digitHeight, 0);
    for (var y = 0; y < _digitHeight; y++) {
      for (var x = 0; x < _digitWidth; x++) {
        final pixel = captcha.getPixel(left + x, 6 + y);
        final darkest = captcha.numChannels < 3
            ? pixel.rNormalized
            : math.min(
                pixel.rNormalized,
                math.min(pixel.gNormalized, pixel.bNormalized),
              );
        if (darkest < _inkThreshold) mask[y] |= 1 << x;
      }
    }
    var best = _digitWidth * _digitHeight + 1;
    var second = best;
    int? digit;
    for (var index = 0; index < _templates.length; index++) {
      final template = _templates[index];
      var distance = 0;
      for (var row = 0; row < _digitHeight; row++) {
        var differences = mask[row] ^ template[row];
        while (differences != 0) {
          differences &= differences - 1;
          distance++;
        }
      }
      if (distance < best) {
        second = best;
        best = distance;
        digit = index + 2;
      } else {
        second = math.min(second, distance);
      }
    }
    return best <= _distanceLimit && second - best >= _separation
        ? digit
        : null;
  }
}
