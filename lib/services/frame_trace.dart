import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

/// 仅在 `--dart-define=FRAME_TRACE=true` 时启用的帧耗时采样，用于真机性能对比。
///
/// 输出 `FRAME_TRACE` 前缀的 logcat 行（每次批量回调一行），不影响正常构建。
/// raster_over / ui_over 是耗时超过 8.33ms（120Hz 一帧预算）的帧数。
class FrameTrace {
  FrameTrace._();

  static const bool enabled = bool.fromEnvironment('FRAME_TRACE');

  static void install() {
    if (!enabled) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) return;
    const budgetUs = 1000000 / 120;
    final ui = timings
        .map((t) => t.buildDuration.inMicroseconds / 1000.0)
        .toList()
      ..sort();
    final raster = timings
        .map((t) => t.rasterDuration.inMicroseconds / 1000.0)
        .toList()
      ..sort();
    final total = timings
        .map((t) => t.totalSpan.inMicroseconds / 1000.0)
        .toList()
      ..sort();
    final rasterOver =
        timings.where((t) => t.rasterDuration.inMicroseconds > budgetUs).length;
    final uiOver =
        timings.where((t) => t.buildDuration.inMicroseconds > budgetUs).length;
    double p(List<double> v, double q) =>
        v[math.min(v.length - 1, (v.length * q).floor())];
    double avg(List<double> v) => v.fold<double>(0, (a, b) => a + b) / v.length;
    // ignore: avoid_print
    print(
        'FRAME_TRACE n=${timings.length} raster_over=$rasterOver ui_over=$uiOver ui_avg=${avg(ui).toStringAsFixed(2)} ui_max=${ui.last.toStringAsFixed(2)} raster_avg=${avg(raster).toStringAsFixed(2)} raster_min=${raster.first.toStringAsFixed(2)} raster_p90=${p(raster, 0.9).toStringAsFixed(2)} raster_max=${raster.last.toStringAsFixed(2)} total_p90=${p(total, 0.9).toStringAsFixed(2)}');
  }
}
