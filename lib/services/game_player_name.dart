import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_locale.dart';

/// 两款游戏共用已有的设备本地随机编号，不取学号、姓名或设备标识。
Future<String> localGamePlayerName() async {
  const key = 'doudizhu_player_number';
  final prefs = await SharedPreferences.getInstance();
  final value = prefs.get(key);
  if (value is int && value >= 1000 && value <= 9999) {
    return S.trArgs('玩家 {n}', {'n': value});
  }
  final number = 1000 + Random.secure().nextInt(9000);
  await prefs.setInt(key, number);
  return S.trArgs('玩家 {n}', {'n': number});
}

/// 旧版客户端仍可能上传自由文本。只展示符合编号格式的称呼。
String numberedPlayerLabel(String raw, {required String fallback}) {
  final match = RegExp(r'^(?:玩家|Player) ([1-9][0-9]{3})$').firstMatch(raw);
  return match == null ? fallback : S.trArgs('玩家 {n}', {'n': match[1]!});
}
