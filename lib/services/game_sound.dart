import 'game_score.dart';
import 'package:flutter/services.dart';

void unlock() {}
Future<bool> play(String game) async {
  try {
    return await const MethodChannel('wxxy/game_sound')
            .invokeMethod<bool>('play', game) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> clip(String id, double volume, {bool loop = false}) async {
  try {
    return await const MethodChannel('wxxy/game_sound').invokeMethod<bool>(
            'clip', {
          'id': id,
          'volume': volume,
          'loop': loop,
          'pcm': GameScore.pcm(id)
        }) ??
        false;
  } catch (_) {
    return false;
  }
}

Future<void> stopMusic() async {
  try {
    await const MethodChannel('wxxy/game_sound')
        .invokeMethod<void>('stopMusic');
  } catch (_) {}
}
