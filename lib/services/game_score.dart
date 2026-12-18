import 'dart:math' as math;
import 'dart:typed_data';

/// 两段原创循环和游戏提示音。单声道 16 kHz，末尾留出自然衰减。
abstract final class GameScore {
  static const rate = 16000;
  static const _tunes = {
    'gomoku': [
      64,
      67,
      71,
      74,
      72,
      67,
      64,
      62,
      60,
      64,
      67,
      72,
      71,
      67,
      62,
      59,
      57,
      60,
      64,
      67,
      69,
      64,
      62,
      60,
      55,
      59,
      62,
      67,
      71,
      69,
      67,
      62
    ],
    'ddz': [
      62,
      66,
      69,
      71,
      74,
      0,
      71,
      69,
      67,
      71,
      74,
      76,
      74,
      71,
      69,
      0,
      59,
      62,
      66,
      69,
      71,
      0,
      69,
      66,
      57,
      61,
      64,
      67,
      69,
      67,
      64,
      61
    ]
  };
  static const effects = {
    'reply': [62, 55],
    'undo': [76, 69],
    'win': [67, 71, 74, 79],
    'lose': [67, 64, 60],
    'deal': [57, 63, 66, 69],
    'pass': [55, 52],
    'bid': [67, 74],
    'bomb': [48, 43, 36, 31],
    'cards': [67, 72, 76],
    'draw': [64, 67, 64],
  };
  static final _cache = <String, Uint8List>{};
  static Uint8List pcm(String id) => _cache.putIfAbsent(id, () => render(id));
  static Uint8List render(String id) {
    final song = _tunes[id];
    final notes = song ?? effects[id]!;
    final beat = song == null
        ? (id == 'deal' ? 660 : 1340)
        : id == 'gomoku'
            ? 8000
            : 5600;
    final samples = Int16List(
        song == null ? beat * notes.length + 2500 : beat * notes.length);
    void key(int offset, int pitch, int frames, double level) {
      if (pitch == 0) return;
      final step = 2 * math.pi * 440 * math.pow(2, (pitch - 69) / 12) / rate;
      // 二阶递推避免逐采样计算三角函数。
      final k = 2 * math.cos(step);
      double a = 0, b = math.sin(step);
      for (int i = 0; i < frames; i++) {
        final p = (offset + i) % samples.length;
        final decay = 1 - i / frames;
        final sample = a * level * math.min(1.0, i / 90) * decay * decay;
        samples[p] = (samples[p] + sample.round()).clamp(-32767, 32767);
        final v = k * b - a;
        a = b;
        b = v;
      }
    }

    for (final (i, pitch) in notes.indexed) {
      key(i * beat, pitch, song == null ? beat + 2250 : beat * 2,
          song == null ? 12500 : 4300);
      if (song != null && i % 4 == 0) key(i * beat, pitch - 12, beat * 4, 2800);
      if (pitch > 0 && id == 'ddz') key(i * beat, pitch + 12, beat, 1100);
    }
    return samples.buffer.asUint8List();
  }
}
