import 'package:flutter/services.dart';

/// 开屏授权不请求坐标。坐标只在用户点击离线地图的定位控件后由浏览器处理。
abstract final class CampusLocation {
  static const _channel = MethodChannel('wxxy/campus_location');

  static Future<String> check({bool request = false}) async {
    try {
      return await _channel
              .invokeMethod<String>(request ? 'request' : 'status') ??
          'denied';
    } on PlatformException {
      return 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    }
  }

  static Future<bool> settings(String status) async {
    try {
      return await _channel.invokeMethod<bool>('settings', status) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
