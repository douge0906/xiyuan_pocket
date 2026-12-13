import 'package:flutter/material.dart';

/// 经典画布的色调。沿用原有 ARGB 存储，旧色盘选出的深色、透明色也走同一明度约束。
abstract final class PageTint {
  static const presets = <(String, Color?)>[
    ('默认', null),
    ('晴空', Color(0xffedf3fa)),
    ('青瓷', Color(0xffedf6f0)),
    ('奶杏', Color(0xfffaf6ee)),
    ('樱雪', Color(0xffffe5ed)),
    ('藤紫', Color(0xffede6ff)),
  ];

  static bool matches(Color? a, Color? b) =>
      a?.withAlpha(255).toARGB32() == b?.withAlpha(255).toARGB32();

  static LinearGradient? gradient(Color? seed, bool dark) {
    if (seed == null) return null;
    final tone = HSLColor.fromColor(seed);
    // 提亮日间、压低夜间的色阶。保留灰阶底色，不把中性色误判成红色。
    final chroma = (tone.saturation * 2.8).clamp(0.0, 1.0);
    final strength = seed.a;
    Color stop(double offset, double lightness, double saturation) =>
        HSLColor.fromAHSL(
                1, (tone.hue + offset) % 360, saturation * chroma, lightness)
            .toColor();
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? [
              stop(-16, .075 + .115 * strength, .45 * strength),
              stop(16, .071 + .035 * strength, .34 * strength),
            ]
          : [
              stop(-16, 1 - .055 * strength, .86),
              stop(16, 1 - .125 * strength, .80),
            ],
    );
  }
}
