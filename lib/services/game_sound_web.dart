import 'game_score.dart';
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:html' as html;
import 'dart:js_util' as js;

Object? _audio;
void unlock() {
  try {
    final ctor = js.getProperty<Object?>(html.window, 'AudioContext') ??
        js.getProperty<Object?>(html.window, 'webkitAudioContext');
    if (ctor == null) return;
    final a = _audio ??= js.callConstructor<Object>(ctor, []);
    if (js.getProperty(a, 'state') == 'suspended') {
      final promise = js.callMethod<Object>(a, 'resume', []);
      js.promiseToFuture<void>(promise).catchError((Object _) {});
    }
  } catch (_) {
    _audio = null;
  }
}

Future<bool> play(String game) async {
  unlock();
  final a = _audio;
  if (a == null) return _playClip(game);
  try {
    final now = js.getProperty<num>(a, 'currentTime').toDouble();
    for (final (hz, amp, delay) in (game == 'gomoku'
        ? [(740, .32, 0.0), (1310, .12, 0.0)]
        : [(580, .24, 0.0), (870, .22, .044)])) {
      final o = js.callMethod<Object>(a, 'createOscillator', []);
      final g = js.callMethod<Object>(a, 'createGain', []);
      final env = js.getProperty<Object>(g, 'gain');
      js.setProperty(js.getProperty<Object>(o, 'frequency'), 'value', hz);
      js.callMethod(env, 'setValueAtTime', [.0001, now + delay]);
      js.callMethod(env, 'linearRampToValueAtTime', [amp, now + delay + .003]);
      js.callMethod(
          env, 'exponentialRampToValueAtTime', [.0001, now + delay + .105]);
      js.callMethod(o, 'connect', [g]);
      js.callMethod(g, 'connect', [js.getProperty(a, 'destination')]);
      js.callMethod(o, 'start', [now + delay]);
      js.callMethod(o, 'stop', [now + delay + .112]);
    }
    return true;
  } catch (_) {
    return _playClip(game);
  }
}

// 部分 WebView 仅提供媒体元素。短音在本地生成，每种游戏最多缓存一段。
final _players = <String, html.AudioElement>{};
Future<bool> _playClip(String game) async {
  try {
    final player =
        _players.putIfAbsent(game, () => html.AudioElement(_clip(game)));
    if (player.readyState > 0) player.currentTime = 0;
    await player.play().timeout(const Duration(seconds: 2));
    return true;
  } catch (_) {
    _players.remove(game)?.pause();
    return false;
  }
}

String _clip(String game) {
  const rate = 24000, size = rate * 16 ~/ 100 * 2;
  final data = ByteData(44 + size);
  void word(int offset, int value) =>
      data.setUint16(offset, value, Endian.little);
  void dword(int offset, int value) =>
      data.setUint32(offset, value, Endian.little);
  void tag(int offset, String id) =>
      data.buffer.asUint8List(offset, id.length).setAll(0, id.codeUnits);
  tag(0, 'RIFF');
  dword(4, 36 + size);
  tag(8, 'WAVEfmt ');
  dword(16, 16);
  word(20, 1);
  word(22, 1);
  dword(24, rate);
  dword(28, rate * 2);
  word(32, 2);
  word(34, 16);
  tag(36, 'data');
  dword(40, size);
  double pulse(double x, int hz) => x < 0
      ? 0
      : math.min(1.0, x / .002) *
          math.exp(-49 * x) *
          math.sin(2 * math.pi * hz * x);
  for (var i = 0; i < size; i += 2) {
    final t = i / (rate * 2);
    final sample = game == 'gomoku'
        ? pulse(t, 740) + .38 * pulse(t, 1310)
        : .86 * pulse(t, 580) + .76 * pulse(t - .044, 870);
    data.setInt16(44 + i, (sample * 16000).round(), Endian.little);
  }
  return 'data:audio/wav;base64,${base64Encode(data.buffer.asUint8List())}';
}

Object? _music;
Future<void> stopMusic() async {
  final source = _music;
  _music = null;
  if (source != null) {
    try {
      js.callMethod(source, 'stop', []);
    } catch (_) {}
    try {
      js.callMethod(source, 'disconnect', []);
    } catch (_) {}
  }
}

Future<bool> clip(String id, double volume, {bool loop = false}) async {
  unlock();
  final a = _audio;
  if (a == null) return false;
  if (loop) stopMusic();
  try {
    final bytes = GameScore.pcm(id);
    final samples = Int16List.view(bytes.buffer);
    final buffer = js.callMethod<Object>(
        a, 'createBuffer', [1, samples.length, GameScore.rate]);
    final channel = js.callMethod<Float32List>(buffer, 'getChannelData', [0]);
    for (int i = 0; i < samples.length; i++) {
      channel[i] = samples[i] * volume / 32768;
    }
    final node = js.callMethod<Object>(a, 'createBufferSource', []);
    js.setProperty(node, 'buffer', buffer);
    js.setProperty(node, 'loop', loop);
    js.callMethod(node, 'connect', [js.getProperty(a, 'destination')]);
    js.callMethod(node, 'start', [0]);
    if (loop) _music = node;
    return true;
  } catch (_) {
    return false;
  }
}
